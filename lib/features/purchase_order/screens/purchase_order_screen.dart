import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  PurchaseOrder? _existingPO;
  SalesPipeline? _pipeline;
  PmPurchase? _vendor;
  bool _hasStoreEntry = false;
  final Map<int, bool> _purchasedChecked = {};
  final Map<int, double> _purchasedQtyDraft = {};
  final Map<int, TextEditingController> _purchasedQtyControllers = {};
  bool _dirtyPurchased = false;

  bool get _isPlaced =>
      _existingPO != null && _existingPO!.status != PurchaseOrderStatus.pending;

  String _quantity(double qty) =>
      qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toString();

  void _syncPurchasedState(PurchaseOrder order) {
    final needed = <int>{};
    for (int i = 0; i < order.items.length; i++) {
      needed.add(i);
      final pQty = order.items[i].purchasedQty.clamp(0.0, order.items[i].qty);
      _purchasedChecked[i] = pQty > 0.000000001;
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

      final poData = await supabase
          .from('purchase_orders')
          .select()
          .eq('pipeline_id', widget.pipelineId)
          .maybeSingle();

      if (poData != null) {
        _existingPO = PurchaseOrder.fromJson(poData);
        _notesController.text = _existingPO!.purchaseNotes ?? '';
        _syncPurchasedState(_existingPO!);
      }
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
    final order = _existingPO;
    if (order == null || _isSaving || !GlobalClickGuard.canClick(cooldownMs: 800)) {
      return;
    }
    if (!_validatePurchasedItems(order)) return;

    setState(() => _isSaving = true);
    try {
      final items = order.items.map((line) => line.toJson()).toList();
      for (int i = 0; i < order.items.length; i++) {
        final checked = _purchasedChecked[i] ?? false;
        final val = checked
            ? (_purchasedQtyDraft[i] ?? 0.0).clamp(0.0, order.items[i].qty)
            : 0.0;
        items[i]['purchased_qty'] = val;
      }
      final hasBalance = items.map(PoItem.fromJson).any(
            (line) => line.qty - line.purchasedQty > 0.000000001,
          );
      final updated = await ref
          .read(supabaseClientProvider)
          .from('purchase_orders')
          .update({
            'items': items,
            'status': hasBalance ? 'ordered' : 'received',
          })
          .eq('id', order.id)
          .eq('updated_at', order.updatedAt.toUtc().toIso8601String())
          .select()
          .maybeSingle();
      if (updated == null) {
        throw StateError(
            'This order changed. Reopen it to refresh purchased quantities.');
      }
      ref.invalidate(pipelineDetailProvider(widget.pipelineId));
      ref.invalidate(purchaseQueueProvider);
      if (mounted) {
        setState(() {
          _existingPO = PurchaseOrder.fromJson(updated);
          _syncPurchasedState(_existingPO!);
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
    final purchaseOrder = issue
        ? PurchaseOrder.fromJson({
            'id': order.id,
            'pipeline_id': order.pipelineId,
            'po_number': order.poNumber,
            'vendor_details': order.vendorDetails.toJson(),
            'items': order.items.map((item) => item.toJson()).toList(),
            'purchase_notes': order.purchaseNotes,
            'status': 'ordered',
            'created_at': order.createdAt.toIso8601String(),
          })
        : order;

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
    final order = _existingPO;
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
    if (order != null) {
      for (int i = 0; i < order.items.length; i++) {
        final req = order.items[i].qty;
        final checked = _purchasedChecked[i] ?? false;
        final pQty = isPlaced
            ? (checked ? (_purchasedQtyDraft[i] ?? 0.0).clamp(0.0, req) : 0.0)
            : 0.0;
        if (req - pQty > 0.000000001) balanceItemsCount++;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Purchase Order'),
        actions: [
          if (isPlaced && order != null)
            IconButton(
              tooltip: 'Preview Purchase PDF',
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
              icon: const Icon(Icons.picture_as_pdf_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: AppSpacing.pagePadding,
        children: [
          // Header Card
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

            // Summary Banner (when placed)
            if (isPlaced) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: balanceItemsCount == 0
                      ? const Color(0xFFF0FDF4)
                      : AppColors.primarySurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: balanceItemsCount == 0
                        ? const Color(0xFF86EFAC)
                        : AppColors.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      balanceItemsCount == 0
                          ? Icons.verified_rounded
                          : Icons.checklist_rounded,
                      size: 18,
                      color: balanceItemsCount == 0
                          ? const Color(0xFF15803D)
                          : AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        balanceItemsCount == 0
                            ? 'All ${order.items.length} item(s) have been purchased (Balance Qty = 0).'
                            : 'Tick "Purchased" for each item and enter the purchased quantity. $balanceItemsCount item${balanceItemsCount == 1 ? '' : 's'} remaining.',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: balanceItemsCount == 0
                              ? const Color(0xFF166534)
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Section Title
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Purchase Items (${order.items.length})',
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
                                  for (int i = 0; i < order.items.length; i++) {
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

            // Item Cards (Store Items Style)
            for (int idx = 0; idx < order.items.length; idx++)
              () {
                final item = order.items[idx];
                final checked = _purchasedChecked[idx] ?? false;
                final draftQty = _purchasedQtyDraft[idx] ?? 0.0;
                final effectiveQty =
                    checked ? draftQty.clamp(0.0, item.qty) : 0.0;
                final balanceQty = (item.qty - effectiveQty).clamp(0.0, item.qty);
                final isBalanced = balanceQty <= 0.000000001;
                final ctrl =
                    _purchasedQtyControllers[idx] ??= TextEditingController();

                String? inlineError;
                if (isPlaced && checked) {
                  if (!draftQty.isFinite || draftQty <= 0) {
                    inlineError = 'purchased_qty must be greater than 0';
                  } else if (draftQty - item.qty > 0.000000001) {
                    inlineError =
                        'Cannot exceed Required Qty (${_quantity(item.qty)})';
                  }
                }

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: inlineError != null
                          ? AppColors.error
                          : (isPlaced && isBalanced
                              ? const Color(0xFF86EFAC)
                              : AppColors.border),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              '${idx + 1}. ${item.description}',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Unit: ${item.unit}',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Required Qty',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_quantity(item.qty)} ${item.unit}',
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (isPlaced) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: isBalanced
                                      ? const Color(0xFFF0FDF4)
                                      : const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isBalanced
                                        ? const Color(0xFF86EFAC)
                                        : const Color(0xFFFCD34D),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Balance Qty',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_quantity(balanceQty)} ${item.unit}',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: isBalanced
                                            ? const Color(0xFF15803D)
                                            : const Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (isPlaced && _hasStoreEntry) ...[
                        const SizedBox(height: 6),
                        CheckboxListTile(
                          value: checked,
                          onChanged: _isSaving
                              ? null
                              : (val) {
                                  setState(() {
                                    final isNowChecked = val == true;
                                    _purchasedChecked[idx] = isNowChecked;
                                    if (!isNowChecked) {
                                      _purchasedQtyDraft[idx] = 0;
                                      ctrl.clear();
                                    } else if ((_purchasedQtyDraft[idx] ?? 0) <=
                                        0) {
                                      _purchasedQtyDraft[idx] = item.qty;
                                      ctrl.text = _quantity(item.qty);
                                    }
                                    _dirtyPurchased = true;
                                  });
                                },
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text(
                            'Purchased',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (checked) ...[
                          TextField(
                            controller: ctrl,
                            enabled: !_isSaving,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: 'purchased_qty (${item.unit})',
                              hintText: 'Max ${_quantity(item.qty)}',
                              errorText: inlineError,
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onChanged: (text) {
                              setState(() {
                                _purchasedQtyDraft[idx] =
                                    double.tryParse(text.trim()) ?? 0;
                                _dirtyPurchased = true;
                              });
                            },
                          ),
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
}
