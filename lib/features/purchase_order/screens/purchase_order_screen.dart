import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/models/purchase_order.dart';
import '../../../core/models/customer.dart';
import '../../../core/models/product.dart';
import '../../../core/models/pipeline.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../pipelines/providers/pipelines_provider.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/widgets/pdf_preview_screen.dart';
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

  bool get _isPlaced =>
      _existingPO != null && _existingPO!.status != PurchaseOrderStatus.pending;

  String _quantity(double qty) =>
      qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toString();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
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

  Future<void> _submitPO() async {
    final order = _existingPO;
    final vendor = _vendor;
    if (!_hasStoreEntry ||
        order == null ||
        vendor == null ||
        order.items.isEmpty ||
        _isSaving) {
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

  Future<void> _recordPurchase(int index) async {
    final order = _existingPO!;
    final item = order.items[index];
    final balance = item.qty - item.purchasedQty;
    double? quantity = balance;
    final add = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Record purchase for ${item.description}'),
        content: TextFormField(
          initialValue: _quantity(balance),
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Additional purchased quantity',
            helperText: 'Remaining ${_quantity(balance)} ${item.unit}',
          ),
          onChanged: (text) => quantity = double.tryParse(text.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, quantity),
            child: const Text('Record purchase'),
          ),
        ],
      ),
    );
    if (add == null || !mounted || _isSaving) return;
    if (!add.isFinite || add <= 0 || add - balance > 0.000000001) {
      _showPurchaseError(
          'Enter a positive quantity up to ${_quantity(balance)}.');
      return;
    }
    setState(() => _isSaving = true);
    try {
      final items = order.items.map((line) => line.toJson()).toList();
      items[index]['purchased_qty'] =
          (item.purchasedQty + add).clamp(0.0, item.qty);
      final hasBalance = items.map(PoItem.fromJson).any(
            (line) => line.qty - line.purchasedQty > 0.000000001,
          );
      final updated = await ref
          .read(supabaseClientProvider)
          .from('purchase_orders')
          .update(
              {'items': items, 'status': hasBalance ? 'ordered' : 'received'})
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
        setState(() => _existingPO = PurchaseOrder.fromJson(updated));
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
    return Scaffold(
      appBar: AppBar(title: const Text('Purchase Order')),
      body: ListView(
        padding: AppSpacing.pagePadding,
        children: [
          if (_pipeline?.customer != null)
            Text(_pipeline!.customer!.companyName),
          if (order != null) Text(order.poNumber),
          if (order == null || order.items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(_hasStoreEntry
                  ? 'Store covers all required quantities.'
                  : 'Save the availability entry in Factory Order to calculate the purchase balance.'),
            )
          else ...[
            const SizedBox(height: 16),
            if (!_hasStoreEntry)
              const Text(
                  'Save the Store availability entry to use this purchase order for dispatch.'),
            if (isPlaced)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(order.vendorDetails.vendorName),
                subtitle: const Text('Vendor'),
                trailing: IconButton(
                  tooltip: 'Preview purchase PDF',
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
              )
            else ...[
              vendors.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) => Text('Unable to load vendors: $error'),
                data: (entries) => DropdownButtonFormField<String>(
                  key: ValueKey(_vendor?.id),
                  initialValue:
                      entries.any((vendor) => vendor.id == _vendor?.id)
                          ? _vendor?.id
                          : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vendor'),
                  items: [
                    for (final vendor in entries)
                      DropdownMenuItem(
                          value: vendor.id, child: Text(vendor.siteName)),
                  ],
                  onChanged: _isSaving || entries.isEmpty
                      ? null
                      : (id) {
                          setState(() => _vendor =
                              entries.firstWhere((vendor) => vendor.id == id));
                        },
                ),
              ),
              TextButton.icon(
                onPressed: _isSaving ? null : _addVendor,
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Add vendor'),
              ),
              if (_vendor != null)
                Text('Selected vendor: ${_vendor!.siteName}'),
              TextField(
                controller: _notesController,
                enabled: !_isSaving,
                decoration: const InputDecoration(labelText: 'Purchase notes'),
                maxLines: 3,
              ),
            ],
            const SizedBox(height: 16),
            for (final entry in order.items.asMap().entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value.description),
                subtitle: Text(
                  '${_quantity(entry.value.qty)} ${entry.value.unit} required'
                  '${isPlaced ? ' · ${_quantity(entry.value.purchasedQty)} purchased' : ''}',
                ),
                trailing: isPlaced &&
                        _hasStoreEntry &&
                        entry.value.qty - entry.value.purchasedQty > 0.000000001
                    ? TextButton(
                        onPressed:
                            _isSaving ? null : () => _recordPurchase(entry.key),
                        child: const Text('Record purchase'),
                      )
                    : null,
              ),
            if (!isPlaced)
              FilledButton.icon(
                onPressed: _isSaving || !_hasStoreEntry || _vendor == null
                    ? null
                    : _submitPO,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label:
                    Text(_isSaving ? 'Generating…' : 'Generate purchase PDF'),
              ),
          ],
        ],
      ),
    );
  }
}
