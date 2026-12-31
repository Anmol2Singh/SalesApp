// lib/features/sales_order/widgets/delivery_challan_modal.dart

import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/models/customer.dart';
import '../../../core/models/product.dart';
import '../../../core/models/pipeline.dart';
import '../../../core/models/sales_order.dart';
import '../../../core/models/factory_order.dart';
import '../../../core/models/purchase_order.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/global_click_guard.dart';
import '../../../core/widgets/pdf_preview_screen.dart';
import '../../../core/widgets/searchable_dropdown.dart';
import '../../auth/providers/auth_provider.dart';
import '../../pipelines/providers/pipelines_provider.dart';
import '../../pipelines/widgets/work_progress_box.dart';
import '../../complaints/providers/complaints_provider.dart';
import '../../complaints/data/models/complaint_model.dart';
import '../../../core/auth/role_access.dart';
import '../../../core/auth/permission_registry.dart';
import '../../../core/auth/user_permissions_provider.dart';

enum _ChallanSource {
  store('Store item'),
  purchaseOrder('Purchase Order'),
  boqCustomer('BOQ item (Customer)'),
  salesOrder('Sales Order');

  final String label;
  const _ChallanSource(this.label);
}

class _ChallanItemRow {
  String name;
  String uom; // Fixed from inventory (NOS, Mtr, Set, etc.)
  double qty; // Selected quantity (min 1)
  double? requiredQty; // Total required quantity from SO or BOQ
  double sentQty; // Quantity already delivered in previous challans
  String? remark; // Note / serial number
  _ChallanSource source;

  _ChallanItemRow({
    required this.name,
    this.uom = 'NOS',
    required this.qty,
    this.requiredQty,
    this.sentQty = 0.0,
    this.remark,
    this.source = _ChallanSource.store,
  });

  double get pendingQty => ((requiredQty ?? qty) - sentQty).clamp(0.0, 999999.0);
}

class DeliveryChallanModal extends ConsumerStatefulWidget {
  final String pipelineId;
  final Customer customer;
  final Map<String, dynamic>? existingChallan;

  const DeliveryChallanModal({
    super.key,
    required this.pipelineId,
    required this.customer,
    this.existingChallan,
  });

  static Future<void> show(
    BuildContext context, {
    required String pipelineId,
    required Customer customer,
    Map<String, dynamic>? existingChallan,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DeliveryChallanModal(
        pipelineId: pipelineId,
        customer: customer,
        existingChallan: existingChallan,
      ),
    );
  }

  @override
  ConsumerState<DeliveryChallanModal> createState() =>
      _DeliveryChallanModalState();
}

class _DeliveryChallanModalState extends ConsumerState<DeliveryChallanModal> {
  DateTime _challanDate = DateTime.now();
  final _vehicleNumberController = TextEditingController();
  final _shippingCompanyController = TextEditingController();
  final _driverContactController = TextEditingController();
  final _deliveryPersonController = TextEditingController();
  String? _selectedDeliveryPerson;
  List<String> _customDeliveryPersons = [];
  List<String> _savedVehicles = [];
  String? _defaultVehicle;

  final List<_ChallanItemRow> _items = [];
  final Map<int, TextEditingController> _remarkControllers = {};
  final Map<int, TextEditingController> _qtyControllers = {};
  final Set<_ChallanSource> _selectedSources = {};
  List<PurchaseOrder> _dbPurchaseOrders = [];

  bool _initialized = false;
  bool _isGenerating = false;

  bool get _canGenerateChallan {
    final vNum = _vehicleNumberController.text.trim();
    final ship = _shippingCompanyController.text.trim();
    final person = _deliveryPersonController.text.trim().isNotEmpty
        ? _deliveryPersonController.text.trim()
        : (_selectedDeliveryPerson?.trim() ?? '');
    return vNum.isNotEmpty &&
        ship.isNotEmpty &&
        person.isNotEmpty &&
        _items.isNotEmpty &&
        _items.every((it) => it.qty > 0);
  }

  @override
  void initState() {
    super.initState();
    _vehicleNumberController.addListener(_onFormFieldChanged);
    _shippingCompanyController.addListener(_onFormFieldChanged);
    _deliveryPersonController.addListener(_onFormFieldChanged);
    _loadCustomDeliveryPersons();
    _loadSavedVehicles();
    _loadAllPurchaseOrders();
    // Prefetch technicians immediately so they are cached before the user taps "Select person..."
    ref.read(availableTechniciansProvider.future).catchError((_) => <TechnicianInfo>[]);
  }

  Future<void> _loadAllPurchaseOrders() async {
    try {
      final supabase = ref.read(supabaseClientProvider);
      final rows = await supabase
          .from('purchase_orders')
          .select()
          .eq('pipeline_id', widget.pipelineId)
          .order('created_at', ascending: true);
      final parsed = (rows as List)
          .map((r) => PurchaseOrder.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
      if (mounted) {
        setState(() {
          _dbPurchaseOrders = parsed;
        });
      }
    } catch (_) {}
  }

  void _onFormFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _vehicleNumberController.removeListener(_onFormFieldChanged);
    _shippingCompanyController.removeListener(_onFormFieldChanged);
    _deliveryPersonController.removeListener(_onFormFieldChanged);
    _vehicleNumberController.dispose();
    _shippingCompanyController.dispose();
    _driverContactController.dispose();
    _deliveryPersonController.dispose();
    for (final c in _remarkControllers.values) {
      c.dispose();
    }
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCustomDeliveryPersons() async {
    try {
      final supabase = ref.read(supabaseClientProvider);
      final res = await supabase
          .from('qg_settings')
          .select('value')
          .eq('key', 'delivery_challan_persons')
          .maybeSingle();
      if (res != null && res['value'] is Map && res['value']['persons'] is List) {
        if (mounted) {
          setState(() {
            _customDeliveryPersons = List<String>.from(res['value']['persons'] as List);
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCustomDeliveryPersons(List<String> list) async {
    setState(() {
      _customDeliveryPersons = list;
    });
    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('qg_settings').upsert({
        'key': 'delivery_challan_persons',
        'value': {'persons': list},
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _loadSavedVehicles() async {
    try {
      final supabase = ref.read(supabaseClientProvider);
      final res = await supabase
          .from('qg_settings')
          .select('value')
          .eq('key', 'delivery_challan_vehicles')
          .maybeSingle();
      if (res != null && res['value'] is Map) {
        final map = res['value'] as Map;
        final list = map['vehicles'] is List
            ? List<String>.from(map['vehicles'] as List)
                .map((v) => v.trim())
                .where((v) => v.isNotEmpty)
                .toList()
            : <String>[];
        final defVal = map['default_vehicle']?.toString().trim();
        final resolvedDefault = (defVal != null && list.contains(defVal))
            ? defVal
            : null;
        if (mounted) {
          setState(() {
            _savedVehicles = list;
            _defaultVehicle = resolvedDefault;
            if (_vehicleNumberController.text.trim().isEmpty &&
                resolvedDefault != null &&
                widget.existingChallan == null) {
              _vehicleNumberController.text = resolvedDefault;
            }
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveVehiclesList(List<String> list, {String? defaultVehicle}) async {
    final nextDefault = defaultVehicle != null
        ? (list.contains(defaultVehicle) ? defaultVehicle : null)
        : ((_defaultVehicle != null && list.contains(_defaultVehicle))
            ? _defaultVehicle
            : null);
    setState(() {
      _savedVehicles = list;
      _defaultVehicle = nextDefault;
    });
    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('qg_settings').upsert({
        'key': 'delivery_challan_vehicles',
        'value': {
          'vehicles': list,
          'default_vehicle': nextDefault,
        },
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save vehicle list: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _openAddVehicleDialog() {
    final newCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> addVehicle() async {
            final num = newCtrl.text.trim().toUpperCase();
            if (num.isEmpty) return;
            if (!_savedVehicles.contains(num)) {
              final next = [..._savedVehicles, num];
              await _saveVehiclesList(next);
            }
            newCtrl.clear();
            if (mounted) {
              setState(() => _vehicleNumberController.text = num);
            }
            if (ctx.mounted) setDialogState(() {});
          }

          Future<void> editVehicle(int index) async {
            final oldVal = _savedVehicles[index];
            final editCtrl = TextEditingController(text: oldVal);
            final updated = await showDialog<String>(
              context: ctx,
              builder: (editCtx) => AlertDialog(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                title: const Text('Edit Vehicle Number',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                content: TextField(
                  controller: editCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Vehicle Number',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(editCtx),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(
                        editCtx, editCtrl.text.trim().toUpperCase()),
                    child: const Text('Save'),
                  ),
                ],
              ),
            );
            editCtrl.dispose();
            if (updated == null || updated.isEmpty || updated == oldVal) return;
            final next = List<String>.from(_savedVehicles);
            next[index] = updated;
            final nextDefault =
                _defaultVehicle == oldVal ? updated : _defaultVehicle;
            await _saveVehiclesList(next, defaultVehicle: nextDefault);
            if (_vehicleNumberController.text.trim() == oldVal && mounted) {
              setState(() => _vehicleNumberController.text = updated);
            }
            if (ctx.mounted) setDialogState(() {});
          }

          Future<void> deleteVehicle(int index) async {
            final val = _savedVehicles[index];
            final next = List<String>.from(_savedVehicles)..removeAt(index);
            final nextDefault = _defaultVehicle == val ? null : _defaultVehicle;
            await _saveVehiclesList(next, defaultVehicle: nextDefault ?? '');
            if (_vehicleNumberController.text.trim() == val && mounted) {
              setState(() => _vehicleNumberController.text = nextDefault ?? '');
            }
            if (ctx.mounted) setDialogState(() {});
          }

          Future<void> toggleDefault(String val) async {
            final nextDefault = _defaultVehicle == val ? '' : val;
            await _saveVehiclesList(List<String>.from(_savedVehicles),
                defaultVehicle: nextDefault);
            if (ctx.mounted) setDialogState(() {});
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.local_shipping_outlined,
                    size: 20, color: AppColors.primary),
                SizedBox(width: 8),
                Text('Manage Vehicle Numbers',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: newCtrl,
                          autofocus: true,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            hintText: 'e.g. MH 12 AB 1234',
                            isDense: true,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onSubmitted: (_) => addVehicle(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: addVehicle,
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Tap a vehicle to select it. Use the star to mark a default vehicle.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 8),
                  if (_savedVehicles.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'No saved vehicle numbers yet.',
                          style: TextStyle(color: Color(0xFF94A3B8)),
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _savedVehicles.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final v = _savedVehicles[idx];
                          final isDef = _defaultVehicle == v;
                          final isSel =
                              _vehicleNumberController.text.trim() == v;
                          return Container(
                            decoration: BoxDecoration(
                              color: isSel
                                  ? AppColors.primary.withValues(alpha: 0.08)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSel
                                    ? AppColors.primary
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.only(
                                  left: 12, right: 4),
                              onTap: () {
                                setState(
                                    () => _vehicleNumberController.text = v);
                                Navigator.pop(ctx);
                              },
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      v,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                  if (isDef) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'DEFAULT',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: isDef
                                        ? 'Remove Default'
                                        : 'Set as Default',
                                    iconSize: 18,
                                    color: isDef
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF94A3B8),
                                    onPressed: () => toggleDefault(v),
                                    icon: Icon(isDef
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded),
                                  ),
                                  IconButton(
                                    tooltip: 'Edit',
                                    iconSize: 17,
                                    color: const Color(0xFF475569),
                                    onPressed: () => editVehicle(idx),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete',
                                    iconSize: 17,
                                    color: AppColors.error,
                                    onPressed: () => deleteVehicle(idx),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openManageDeliveryPersonsDialog() {
    final newPersonController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              title: Row(
                children: const [
                  Icon(Icons.tune_outlined, color: AppColors.primary, size: 22),
                  SizedBox(width: 8),
                  Text('Manage Delivery Persons', style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Add or remove custom delivery receivers. These are kept strictly here and not added to technicians.',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: newPersonController,
                            decoration: InputDecoration(
                              hintText: 'Enter full name...',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () async {
                            final name = newPersonController.text.trim();
                            if (name.isEmpty) return;
                            if (!_customDeliveryPersons.contains(name)) {
                              final updated = [..._customDeliveryPersons, name];
                              await _saveCustomDeliveryPersons(updated);
                              setDialogState(() {});
                              newPersonController.clear();
                            }
                          },
                          child: const Text('Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text('Custom Delivery Staff List:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    if (_customDeliveryPersons.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('No custom persons added yet.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _customDeliveryPersons.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (c, idx) {
                            final person = _customDeliveryPersons[idx];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const CircleAvatar(
                                radius: 14,
                                backgroundColor: Color(0xFFE0F2FE),
                                child: Icon(Icons.person, size: 16, color: Color(0xFF0284C7)),
                              ),
                              title: Text(person, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                onPressed: () async {
                                  final updated = List<String>.from(_customDeliveryPersons)..removeAt(idx);
                                  await _saveCustomDeliveryPersons(updated);
                                  setDialogState(() {});
                                },
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openSelectDeliveryPersonSheet() async {
    List<TechnicianInfo> techs = [];
    try {
      final techsAsync = ref.read(availableTechniciansProvider);
      if (techsAsync.hasValue && techsAsync.value != null && techsAsync.value!.isNotEmpty) {
        techs = techsAsync.value!;
      } else {
        techs = await ref.read(availableTechniciansProvider.future);
      }
    } catch (_) {
      techs = [];
    }
    final List<Map<String, String>> allOptions = [];

    for (final t in techs) {
      allOptions.add({
        'name': t.name,
        'role': 'Technician',
        'phone': t.phone ?? '',
      });
    }
    for (final cp in _customDeliveryPersons) {
      allOptions.add({
        'name': cp,
        'role': 'Delivery Staff',
        'phone': '',
      });
    }

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (dialogCtx, setSheetState) {
            final filtered = allOptions.where((opt) {
              final q = query.toLowerCase().trim();
              if (q.isEmpty) return true;
              return (opt['name'] ?? '').toLowerCase().contains(q) ||
                  (opt['phone'] ?? '').toLowerCase().contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(dialogCtx).size.height * 0.75,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: const [
                          Icon(Icons.badge_outlined, color: AppColors.primary, size: 22),
                          SizedBox(width: 8),
                          Text(
                            'Select Person Taking Delivery',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Search technician or delivery staff...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onChanged: (val) => setSheetState(() => query = val),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.person_off_outlined, size: 40, color: Colors.grey),
                                const SizedBox(height: 8),
                                Text(
                                  query.isEmpty ? 'No persons available' : 'No match for "$query"',
                                  style: const TextStyle(color: Colors.grey),
                                ),
                                if (query.trim().isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _selectedDeliveryPerson = query.trim();
                                        _deliveryPersonController.text = query.trim();
                                      });
                                      Navigator.pop(ctx);
                                    },
                                    icon: const Icon(Icons.check, size: 16),
                                    label: Text('Use "$query"'),
                                  ),
                                ],
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (c, idx) {
                              final item = filtered[idx];
                              final isTech = item['role'] == 'Technician';
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isTech ? const Color(0xFFEDE9FE) : const Color(0xFFE0F2FE),
                                  child: Icon(
                                    isTech ? Icons.handyman_outlined : Icons.local_shipping_outlined,
                                    size: 18,
                                    color: isTech ? const Color(0xFF7C3AED) : const Color(0xFF0284C7),
                                  ),
                                ),
                                title: Text(item['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: item['phone'] != null && item['phone']!.isNotEmpty
                                    ? Text('📞 ${item['phone']}')
                                    : null,
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isTech ? const Color(0xFFF3E8FF) : const Color(0xFFF0FDF4),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: isTech ? const Color(0xFFD8B4FE) : const Color(0xFF86EFAC)),
                                  ),
                                  child: Text(
                                    item['role'] ?? '',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isTech ? const Color(0xFF6B21A8) : const Color(0xFF166534),
                                    ),
                                  ),
                                ),
                                onTap: () {
                                  setState(() {
                                    _selectedDeliveryPerson = item['name'];
                                    _deliveryPersonController.text = item['name'] ?? '';
                                  });
                                  Navigator.pop(ctx);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _syncControllers() {
    for (int i = 0; i < _items.length; i++) {
      if (!_remarkControllers.containsKey(i)) {
        _remarkControllers[i] = TextEditingController(text: _items[i].remark ?? '');
      } else {
        _remarkControllers[i]!.text = _items[i].remark ?? '';
      }
      final qStr = _items[i].qty == _items[i].qty.roundToDouble()
          ? _items[i].qty.toInt().toString()
          : _items[i].qty.toString();
      if (!_qtyControllers.containsKey(i)) {
        _qtyControllers[i] = TextEditingController(text: qStr);
      } else {
        _qtyControllers[i]!.text = qStr;
      }
    }
  }

  /// Returns only Store items that are available (full or partial: availQty > 0)
  /// and not yet fully dispatched.
  List<_ChallanItemRow> _dispatchableStoreItems(SalesPipeline pipeline) {
    final factory = pipeline.factoryOrder;
    if (factory == null || !factory.storeBalanceConfirmed) return [];
    final previous = WorkProgressService.getDeliveryChallans(pipeline).where(
      (challan) => widget.existingChallan == null ||
          !WorkProgressService.sameChallan(challan, widget.existingChallan!),
    );
    final sent = WorkProgressService.dispatchedQuantities(previous);
    final rows = <_ChallanItemRow>[];
    for (final item in factory.storeItems) {
      if (!item.isAvailable || item.availQty <= 0.000000001) continue;
      final key = FactoryStoreItem.keyFor(item.itemName, item.unit);
      final dispatched = sent[key] ?? 0.0;
      final avail = item.availQty.clamp(0.0, item.requiredQty);
      final ready = avail - dispatched;
      if (ready <= 0.000000001) continue;
      rows.add(_ChallanItemRow(
        name: item.itemName,
        uom: item.unit,
        qty: ready,
        requiredQty: avail,
        sentQty: dispatched,
        source: _ChallanSource.store,
      ));
    }
    return rows;
  }

  /// Returns items across all placed POs (DB rows + primary + extra vendor POs)
  /// that are marked as Purchased (purchasedQty > 0 and not marked Not available).
  List<_ChallanItemRow> _purchasedPoItems(SalesPipeline pipeline) {
    // Only subtract quantities dispatched specifically from Purchase Order challans
    // so Store / Sales Order challans never hide newly purchased PO items.
    final previousPoChallans = WorkProgressService.getDeliveryChallans(pipeline)
        .where((challan) {
      if (widget.existingChallan != null &&
          WorkProgressService.sameChallan(challan, widget.existingChallan!)) {
        return false;
      }
      final sources = (challan['sources'] as List?)
              ?.map((e) => e.toString())
              .toSet() ??
          <String>{};
      final srcStr = challan['source']?.toString() ?? '';
      return sources.contains(_ChallanSource.purchaseOrder.name) ||
          srcStr.contains('purchaseOrder');
    });
    final sentFromPo =
        WorkProgressService.dispatchedQuantities(previousPoChallans);

    final allPos = <PurchaseOrder>[];
    final seenPoIds = <String>{};
    for (final dbPo in _dbPurchaseOrders) {
      if (dbPo.status != PurchaseOrderStatus.pending &&
          seenPoIds.add(dbPo.id)) {
        allPos.add(dbPo);
      }
    }
    if (pipeline.purchaseOrder != null &&
        pipeline.purchaseOrder!.status != PurchaseOrderStatus.pending &&
        seenPoIds.add(pipeline.purchaseOrder!.id)) {
      allPos.add(pipeline.purchaseOrder!);
    }
    final notesStr = pipeline.notes ?? '';
    const prefix = '[EXTRA_POS:';
    const suffix = ':EXTRA_POS]';
    if (notesStr.contains(prefix)) {
      final s = notesStr.indexOf(prefix) + prefix.length;
      final e = notesStr.indexOf(suffix, s);
      if (e > s) {
        try {
          final decoded = jsonDecode(notesStr.substring(s, e));
          if (decoded is List) {
            for (final raw in decoded.whereType<Map>()) {
              final extraPo =
                  PurchaseOrder.fromJson(Map<String, dynamic>.from(raw));
              if (seenPoIds.add(extraPo.id)) {
                allPos.add(extraPo);
              }
            }
          }
        } catch (_) {}
      }
    }

    final rows = <_ChallanItemRow>[];
    final seenItemKeys = <String>{};
    for (int i = 0; i < allPos.length; i++) {
      final po = allPos[i];
      // Exclude items that were moved/claimed in another PO (exact match with PO screen & Status PDF)
      final claimedByOthers = <String>{};
      for (int j = 0; j < allPos.length; j++) {
        if (j == i) continue;
        for (final otherItem in allPos[j].items) {
          if (otherItem.notAvailable) continue;
          if (otherItem.purchasedQty > 0.000000001 || j > 0) {
            claimedByOthers.add(otherItem.description.trim().toLowerCase());
          }
        }
      }
      for (final item in po.items) {
        if (item.notAvailable || item.purchasedQty <= 0.000000001) continue;
        final descKey = item.description.trim().toLowerCase();
        if (claimedByOthers.contains(descKey)) continue;
        final key = FactoryStoreItem.keyFor(item.description, item.unit);
        if (!seenItemKeys.add(descKey)) continue;
        final dispatched = sentFromPo[key] ?? 0.0;
        final purchasedQty = item.purchasedQty.clamp(0.0, item.qty);
        final ready = purchasedQty - dispatched;
        if (ready <= 0.000000001) continue;
        rows.add(_ChallanItemRow(
          name: item.description,
          uom: item.unit.isNotEmpty ? item.unit : 'NOS',
          qty: ready,
          requiredQty: purchasedQty,
          sentQty: dispatched,
          source: _ChallanSource.purchaseOrder,
        ));
      }
    }
    return rows;
  }

  List<_ChallanItemRow> _itemsForSource(
      SalesPipeline pipeline, _ChallanSource source) {
    switch (source) {
      case _ChallanSource.store:
        return _dispatchableStoreItems(pipeline);
      case _ChallanSource.purchaseOrder:
        return _purchasedPoItems(pipeline);
      case _ChallanSource.boqCustomer:
        final boq = pipeline.boq;
        if (boq == null) return [];
        return boq.items
            .where((b) =>
                b.scope.toLowerCase() == 'customer' &&
                b.component.trim().isNotEmpty &&
                b.qty > 0)
            .map((b) => _ChallanItemRow(
                  name: b.spec != null && b.spec!.trim().isNotEmpty
                      ? '${b.component} (${b.spec})'
                      : b.component,
                  uom: b.unit.isNotEmpty ? b.unit : 'NOS',
                  qty: b.qty,
                  requiredQty: b.qty,
                  remark: b.remarks,
                  source: _ChallanSource.boqCustomer,
                ))
            .toList();
      case _ChallanSource.salesOrder:
        final so = pipeline.salesOrder;
        if (so == null) return [];
        return so.lineItems
            .where((l) => l.description.trim().isNotEmpty && l.qty > 0)
            .map((l) => _ChallanItemRow(
                  name: l.description,
                  uom: l.uom.isNotEmpty ? l.uom : 'NOS',
                  qty: l.qty,
                  requiredQty: l.qty,
                  remark: l.remark,
                  source: _ChallanSource.salesOrder,
                ))
            .toList();
    }
  }

  void _rebuildItemsFromSelectedSources(SalesPipeline pipeline) {
    _items.clear();
    final seenNames = <String>{};
    for (final src in _ChallanSource.values) {
      if (!_selectedSources.contains(src)) continue;
      for (final row in _itemsForSource(pipeline, src)) {
        final normName = row.name.trim().toLowerCase();
        // Never duplicate an item or sum/increase its qty across selected sources
        if (normName.isEmpty || !seenNames.add(normName)) continue;
        _items.add(row);
      }
    }
    _syncControllers();
  }

  void _initFromPipeline(SalesPipeline pipeline) {
    if (_initialized) return;
    _initialized = true;

    _loadCustomDeliveryPersons();
    _loadSavedVehicles();

    if (widget.existingChallan != null) {
      final ec = widget.existingChallan!;
      if (ec['date'] != null) {
        _challanDate = DateTime.tryParse(ec['date'].toString()) ?? DateTime.now();
      }
      _vehicleNumberController.text = ec['vehicle_number']?.toString() ?? '';
      _shippingCompanyController.text = ec['shipping_company']?.toString() ?? '';
      _driverContactController.text = ec['driver_contact']?.toString() ?? '';
      final dtb = ec['delivery_taken_by']?.toString();
      if (dtb != null && dtb.isNotEmpty) {
        _selectedDeliveryPerson = dtb;
        _deliveryPersonController.text = dtb;
      }
      _items.clear();
      final itemsRaw = ec['items'] as List? ?? [];
      for (final raw in itemsRaw) {
        if (raw is Map) {
          final m = Map<String, dynamic>.from(raw);
          _items.add(_ChallanItemRow(
            name: m['name']?.toString() ?? '',
            uom: (m['uom']?.toString() ?? 'NOS').isNotEmpty ? m['uom'].toString() : 'NOS',
            qty: (m['qty'] as num?)?.toDouble() ?? 1.0,
            requiredQty: (m['required_qty'] as num?)?.toDouble(),
            sentQty: (m['sent_qty'] as num?)?.toDouble() ?? 0.0,
            remark: m['remark']?.toString(),
          ));
        }
      }
      _syncControllers();
      return;
    }

    final so = pipeline.salesOrder;
    if (so != null) {
      _vehicleNumberController.text = so.vehicleNumber ?? '';
      _shippingCompanyController.text = so.shippingCompany ?? '';
    }

    // Start with all source chips deselected by default
    _selectedSources.clear();
    _rebuildItemsFromSelectedSources(pipeline);
  }

  void _updateItemQty(int idx, double delta) {
    setState(() {
      final current = _items[idx].qty;
      final newQty = current + delta;
      if (newQty <= 0) return;
      _items[idx].qty = newQty;
      final qStr = newQty == newQty.roundToDouble()
          ? newQty.toInt().toString()
          : newQty.toString();
      _qtyControllers[idx]?.text = qStr;
    });
  }

  void _removeItem(int idx) {
    setState(() {
      _items.removeAt(idx);
      _remarkControllers.remove(idx)?.dispose();
      _qtyControllers.remove(idx)?.dispose();
      _syncControllers();
    });
  }

  Future<void> _generateChallan(SalesPipeline pipeline) async {
    if (_isGenerating || !GlobalClickGuard.canClick(cooldownMs: 800)) return;
    final vNum = _vehicleNumberController.text.trim();
    final ship = _shippingCompanyController.text.trim();
    final person = _deliveryPersonController.text.trim().isNotEmpty
        ? _deliveryPersonController.text.trim()
        : (_selectedDeliveryPerson?.trim() ?? '');

    if (vNum.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter Vehicle Number before generating challan.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    if (ship.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter Shipping / Transport Company.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    if (person.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select or enter the person taking delivery.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one item to generate a delivery challan.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    for (int i = 0; i < _items.length; i++) {
      if (_items[i].qty <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Item #${i + 1} (${_items[i].name}) must have quantity > 0.'),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }
    }

    final profile = ref.read(currentProfileProvider);
    final perms = ref.read(currentUserPermissionsProvider);
    if (!perms.can(PermissionKeys.dealsDeliveryChallan) &&
        !RoleAccess.canGenerateDeliveryChallan(profile)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Permission Denied: Delivery Challan generation is restricted to Administrators.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isGenerating = true);
    try {
      final supabase = ref.read(supabaseClientProvider);

      final latest = await supabase.from('sales_pipelines')
          .select('*, customers(*), products(*), sales_orders(*), boqs(*), factory_orders(*), purchase_orders(*)')
          .eq('id', widget.pipelineId)
          .single();
      final stockPipeline = SalesPipeline.fromJson(latest);
      final remainingStore = {
        for (final item in _dispatchableStoreItems(stockPipeline))
          FactoryStoreItem.keyFor(item.name, item.uom): item.qty,
      };
      final remainingPo = {
        for (final item in _purchasedPoItems(stockPipeline))
          FactoryStoreItem.keyFor(item.name, item.uom): item.qty,
      };

      for (int i = 0; i < _items.length; i++) {
        final item = _items[i];
        final qty = double.tryParse(_qtyControllers[i]?.text.trim() ?? '');
        if (qty == null || !qty.isFinite || qty <= 0) {
          throw StateError('Enter a valid quantity (> 0) for ${item.name}.');
        }
        if (item.source == _ChallanSource.store &&
            stockPipeline.factoryOrder?.storeBalanceConfirmed == true) {
          final key = FactoryStoreItem.keyFor(item.name, item.uom);
          final available = remainingStore[key] ?? 0.0;
          if (available > 0 && qty - available > 0.000000001) {
            throw StateError(
                'Enter a quantity for ${item.name} up to $available ${item.uom}.');
          }
          if (available > 0) {
            remainingStore[key] = available - qty;
          }
        } else if (item.source == _ChallanSource.purchaseOrder) {
          final key = FactoryStoreItem.keyFor(item.name, item.uom);
          final available = remainingPo[key] ?? 0.0;
          if (available > 0 && qty - available > 0.000000001) {
            throw StateError(
                'Enter a quantity for ${item.name} up to $available ${item.uom}.');
          }
          if (available > 0) {
            remainingPo[key] = available - qty;
          }
        }
        item.qty = qty;
        item.remark = _remarkControllers[i]?.text.trim();
      }

      // Convert items to SalesOrderLineItem for PDF generator
      final List<SalesOrderLineItem> customLineItems = _items.map((it) {
        return SalesOrderLineItem(
          description: it.name,
          qty: it.qty,
          uom: it.uom,
          remark: (it.remark != null && it.remark!.isNotEmpty) ? it.remark : null,
          rate: 0.0,
          discPercent: 0.0,
          amount: 0.0,
        );
      }).toList();

      // Determine next challan sequence number for this deal
      final existingChallans = WorkProgressService.getDeliveryChallans(stockPipeline);
      final existingCount = existingChallans.length;

      final so = pipeline.salesOrder;
      final baseDocRef = so?.salesOrderNumber.isNotEmpty == true
          ? PdfService.formatSalesOrderNumber(so!.salesOrderNumber, so.orderDate)
          : (pipeline.baseQuotationNumber.isNotEmpty ? pipeline.baseQuotationNumber : 'IZY/SO/0001');
      final baseChallanNo = PdfService.formatDeliveryChallanNumber(baseDocRef, _challanDate);

      final nextSuffix = (existingCount + 1).toString().padLeft(2, '0');
      final isEditing = widget.existingChallan != null;
      final existingChallanNo = widget.existingChallan?['challan_number']?.toString();
      final challanNo = (isEditing && existingChallanNo != null && existingChallanNo.isNotEmpty)
          ? existingChallanNo
          : (existingCount == 0 ? '$baseChallanNo-01' : '$baseChallanNo-$nextSuffix');
      final fileName = '${challanNo.replaceAll('/', '_')}.pdf';

      // Fetch template config
      Map<String, dynamic> templateConfig = {};
      try {
        final res = await supabase
            .from('pdf_templates')
            .select()
            .eq('document_type', 'sales_order')
            .maybeSingle();
        if (res != null && res['template_config'] != null) {
          templateConfig = res['template_config'] as Map<String, dynamic>;
        }
      } catch (_) {}

      final product = pipeline.product ??
          Product(
            id: pipeline.productId,
            name: 'Product',
            category: 'Solar',
            baseSpecs: const ProductBaseSpecs(quotationFields: [], boqRequiredFields: []),
            isActive: true,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

      final effectiveSalesOrder = so != null
          ? so.copyWith(
              vehicleNumber: _vehicleNumberController.text.trim().isNotEmpty
                  ? _vehicleNumberController.text.trim()
                  : so.vehicleNumber,
              shippingCompany: _shippingCompanyController.text.trim().isNotEmpty
                  ? _shippingCompanyController.text.trim()
                  : so.shippingCompany,
              lineItems: customLineItems,
            )
          : SalesOrder(
              id: 'so_temp',
              pipelineId: pipeline.id,
              salesOrderNumber: baseDocRef.isNotEmpty ? baseDocRef : 'IZY/SO/0001',
              orderDate: _challanDate,
              vehicleNumber: _vehicleNumberController.text.trim(),
              shippingCompany: _shippingCompanyController.text.trim(),
              billingAddress: pipeline.customer?.address,
              shippingAddress: pipeline.customer?.address,
              lineItems: customLineItems,
              subtotal: 0,
              cgstRate: 0,
              sgstRate: 0,
              cgstAmount: 0,
              sgstAmount: 0,
              igstAmount: 0,
              grandTotal: 0,
              status: SalesOrderStatus.confirmed,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            );

      // Generate Delivery Challan PDF bytes
      final effectiveDeliveryTakenBy = _selectedDeliveryPerson != null && _selectedDeliveryPerson!.isNotEmpty
          ? _selectedDeliveryPerson
          : (_deliveryPersonController.text.trim().isNotEmpty ? _deliveryPersonController.text.trim() : null);

      final pdfBytes = await PdfService.generateDeliveryChallanPdf(
        salesOrder: effectiveSalesOrder,
        customer: widget.customer,
        product: product,
        templateConfig: templateConfig,
        quotationNumber: baseDocRef.isNotEmpty ? baseDocRef : pipeline.baseQuotationNumber,
        challanDate: _challanDate,
        customLineItems: customLineItems,
        customChallanNumber: challanNo,
        deliveryTakenBy: effectiveDeliveryTakenBy,
      );

      final isPureStore = _selectedSources.every((s) =>
              s == _ChallanSource.store || s == _ChallanSource.purchaseOrder) &&
          _selectedSources.isNotEmpty &&
          stockPipeline.factoryOrder?.storeBalanceConfirmed == true;
      final sourceKey = isPureStore
          ? 'store_purchase'
          : (_selectedSources.length == 1 &&
                  _selectedSources.contains(_ChallanSource.boqCustomer)
              ? 'boq_customer'
              : _selectedSources.map((s) => s.name).join(','));

      // Record this Delivery Challan in Work Progress metadata
      final challanRecord = {
        'id': widget.existingChallan?['id']?.toString() ?? 'dc_${DateTime.now().millisecondsSinceEpoch}',
        'challan_number': challanNo,
        'date': _challanDate.toIso8601String(),
        'vehicle_number': _vehicleNumberController.text.trim(),
        'shipping_company': _shippingCompanyController.text.trim(),
        'driver_contact': _driverContactController.text.trim(),
        'delivery_taken_by': effectiveDeliveryTakenBy,
        'source': sourceKey,
        'sources': _selectedSources.map((s) => s.name).toList(),
        'item_count': _items.length,
        'items': _items.map((it) => {
          'name': it.name,
          'qty': it.qty,
          'uom': it.uom,
          'required_qty': it.requiredQty,
          'sent_qty': it.sentQty,
          'pending_qty': it.pendingQty,
          'remark': it.remark,
          'source': it.source.name,
        }).toList(),
        'created_at': widget.existingChallan?['created_at']?.toString() ?? DateTime.now().toUtc().toIso8601String(),
        'created_by': widget.existingChallan?['created_by']?.toString() ?? (profile?.fullName ?? 'Staff'),
        if (isEditing) 'updated_at': DateTime.now().toUtc().toIso8601String(),
        if (isEditing) 'updated_by': profile?.fullName ?? 'Staff',
      };

      await WorkProgressService.saveAnyDeliveryChallan(
        supabase,
        stockPipeline,
        challanRecord,
        isEditing: isEditing,
      );

      // Invalidate pipeline provider so the whole deal screen updates live!
      ref.invalidate(pipelineDetailProvider(widget.pipelineId));

      if (!mounted) return;
      final navigator = Navigator.of(context);
      navigator.pop();
      navigator.push(
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(
            pdfBytes: pdfBytes,
            fileName: fileName,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating Delivery Challan: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pipelineAsync = ref.watch(pipelineDetailProvider(widget.pipelineId));
    final profile = ref.watch(currentProfileProvider);
    final isAdmin = RoleAccess.canGenerateDeliveryChallan(profile);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: pipelineAsync.when(
        data: (pipeline) {
          _initFromPipeline(pipeline);

          final rawSalesOrderNo = pipeline.salesOrder?.salesOrderNumber.isNotEmpty == true
              ? pipeline.salesOrder!.salesOrderNumber
              : (pipeline.baseQuotationNumber.isNotEmpty
                  ? pipeline.baseQuotationNumber
                  : (pipeline.quotation?.quotationNumber ?? '-'));
          final salesOrderNo = rawSalesOrderNo != '-'
              ? (pipeline.salesOrder?.salesOrderNumber.isNotEmpty == true
                  ? PdfService.formatSalesOrderNumber(
                      rawSalesOrderNo,
                      pipeline.salesOrder?.orderDate ?? pipeline.createdAt,
                    )
                  : rawSalesOrderNo)
              : '-';

          final existingChallans = WorkProgressService.getDeliveryChallans(pipeline);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.local_shipping_outlined,
                        size: 22,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                widget.existingChallan != null
                                    ? 'Edit Delivery Challan'
                                    : 'Generate Delivery Challan',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (existingChallans.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Text(
                                    '#${existingChallans.length + 1}',
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Customer: ${widget.customer.companyName}',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Multi-select item source filter chips at top
                if (widget.existingChallan == null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Select item sources (multi-select):',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 38,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: {
                          PointerDeviceKind.touch,
                          PointerDeviceKind.mouse,
                          PointerDeviceKind.trackpad,
                        },
                      ),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        children: _ChallanSource.values.map((src) {
                          final count = _itemsForSource(pipeline, src).length;
                          final selected = _selectedSources.contains(src);
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: Text(
                                '${src.label} ($count)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected
                                      ? Colors.white
                                      : AppColors.textPrimary,
                                ),
                              ),
                              selected: selected,
                              selectedColor: AppColors.primary,
                              checkmarkColor: Colors.white,
                              backgroundColor: AppColors.surfaceVariant,
                              side: BorderSide(
                                color: selected
                                    ? AppColors.primary
                                    : AppColors.border,
                              ),
                              onSelected: (isOn) {
                                setState(() {
                                  if (isOn) {
                                    _selectedSources.add(src);
                                  } else {
                                    _selectedSources.remove(src);
                                  }
                                  _rebuildItemsFromSelectedSources(pipeline);
                                });
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Scrollable form body
                Expanded(
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    children: [
                      // Dispatch details card
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Challan Date:',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: InkWell(
                                    onTap: () async {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate: _challanDate,
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime(2035),
                                      );
                                      if (picked != null) {
                                        setState(() => _challanDate = picked);
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: AppColors.border),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            DateFormat('dd/MM/yyyy').format(_challanDate),
                                            style: const TextStyle(
                                              fontFamily: 'Inter',
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const Icon(Icons.calendar_today, size: 14, color: AppColors.primary),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Ref No. (Sales Order):',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    salesOrderNo,
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 13,
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Vehicle Number:',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Builder(
                                    builder: (context) {
                                      final profile = ref.watch(currentProfileProvider);
                                      final isAdminUser =
                                          (profile?.primaryRole.isAdminEquivalent == true) ||
                                              (profile?.roles.any((r) => r.isAdminEquivalent) ?? false);
                                      final currentVal = _vehicleNumberController.text.trim();
                                      final options = <String>{
                                        ..._savedVehicles,
                                        if (currentVal.isNotEmpty) currentVal,
                                      }.toList();
                                      return Row(
                                        children: [
                                          Expanded(
                                            child: SearchableDropdown<String>(
                                              label: 'Vehicle Number',
                                              hint: options.isEmpty
                                                  ? 'No vehicles added'
                                                  : 'Select vehicle...',
                                              value: currentVal.isNotEmpty &&
                                                      options.contains(currentVal)
                                                  ? currentVal
                                                  : null,
                                              items: options,
                                              itemLabel: (v) => v,
                                              isClearable: true,
                                              decoration: InputDecoration(
                                                hintText: 'Select vehicle...',
                                                isDense: true,
                                                filled: true,
                                                fillColor: Colors.white,
                                                contentPadding: const EdgeInsets.symmetric(
                                                    horizontal: 10, vertical: 8),
                                                border: OutlineInputBorder(
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                              ),
                                              onChanged: (val) {
                                                setState(() {
                                                  _vehicleNumberController.text = val ?? '';
                                                });
                                              },
                                            ),
                                          ),
                                          if (isAdminUser) ...[
                                            const SizedBox(width: 6),
                                            IconButton.outlined(
                                              tooltip: 'Add Vehicle Number (Admin)',
                                              onPressed: _openAddVehicleDialog,
                                              icon: const Icon(Icons.add, size: 18),
                                              style: IconButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                                backgroundColor: Colors.white,
                                                side: BorderSide(color: Colors.grey.shade400),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Shipping / Transport:',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _shippingCompanyController,
                                    decoration: InputDecoration(
                                      hintText: 'e.g. VRL Logistics / Self',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Delivery Taken By:',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: _openSelectDeliveryPersonSheet,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: Colors.grey.shade400),
                                            ),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    _selectedDeliveryPerson != null && _selectedDeliveryPerson!.isNotEmpty
                                                        ? _selectedDeliveryPerson!
                                                        : 'Select person...',
                                                    style: TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 12.5,
                                                      fontWeight: _selectedDeliveryPerson != null && _selectedDeliveryPerson!.isNotEmpty
                                                          ? FontWeight.w600
                                                          : FontWeight.normal,
                                                      color: _selectedDeliveryPerson != null && _selectedDeliveryPerson!.isNotEmpty
                                                          ? AppColors.textPrimary
                                                          : Colors.grey.shade500,
                                                    ),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const Icon(Icons.arrow_drop_down, color: Colors.grey, size: 20),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (isAdmin) ...[
                                        const SizedBox(width: 4),
                                        IconButton(
                                          icon: const Icon(Icons.tune_outlined, size: 20, color: AppColors.primary),
                                          tooltip: 'Manage List (Admins only)',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: _openManageDeliveryPersonsDialog,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Items Section Header with Add Button
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Challan Items',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${_items.length}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Items fetched from deal orders. Rates and amounts are not printed on delivery challans.',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_items.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          alignment: Alignment.center,
                          child: Column(
                            children: [
                              Icon(Icons.inventory_2_outlined, size: 36, color: Colors.grey.shade400),
                              const SizedBox(height: 8),
                              const Text(
                                'No undelivered Store or purchased quantities are available.',
                                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                              ),
                            ],
                          ),
                        )
                      else
                        ..._items.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final item = entry.value;
                          final remarkCtrl = _remarkControllers.putIfAbsent(
                            idx,
                            () => TextEditingController(text: item.remark ?? ''),
                          );
                          final qStr = item.qty == item.qty.roundToDouble()
                              ? item.qty.toInt().toString()
                              : item.qty.toString();
                          final qtyCtrl = _qtyControllers.putIfAbsent(
                            idx,
                            () => TextEditingController(text: qStr),
                          );

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.02),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.primary.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '#${idx + 1}',
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.name,
                                            style: const TextStyle(
                                              fontFamily: 'Inter',
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFF1F5F9),
                                                  borderRadius: BorderRadius.circular(4),
                                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                                ),
                                                child: Text(
                                                  'Unit: ${item.uom}',
                                                  style: const TextStyle(
                                                    fontFamily: 'Inter',
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF475569),
                                                  ),
                                                ),
                                              ),
                                              if (item.requiredQty != null)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFEFF6FF),
                                                    borderRadius: BorderRadius.circular(4),
                                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                                  ),
                                                  child: Text(
                                                    'Req: ${item.requiredQty == item.requiredQty!.roundToDouble() ? item.requiredQty!.toInt() : item.requiredQty} ${item.uom}',
                                                    style: const TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.bold,
                                                      color: Color(0xFF1D4ED8),
                                                    ),
                                                  ),
                                                ),
                                              if (item.sentQty > 0) ...[
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF0FDF4),
                                                    borderRadius: BorderRadius.circular(4),
                                                    border: Border.all(color: const Color(0xFF86EFAC)),
                                                  ),
                                                  child: Text(
                                                    'Sent: ${item.sentQty == item.sentQty.roundToDouble() ? item.sentQty.toInt() : item.sentQty}',
                                                    style: const TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.bold,
                                                      color: Color(0xFF166534),
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: item.pendingQty > 0 ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9),
                                                    borderRadius: BorderRadius.circular(4),
                                                    border: Border.all(
                                                      color: item.pendingQty > 0 ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    'Pending: ${item.pendingQty == item.pendingQty.roundToDouble() ? item.pendingQty.toInt() : item.pendingQty} ${item.uom}',
                                                    style: TextStyle(
                                                      fontFamily: 'Inter',
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.bold,
                                                      color: item.pendingQty > 0 ? const Color(0xFFB45309) : const Color(0xFF64748B),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: AppColors.error, size: 19),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      onPressed: () => _removeItem(idx),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),

                                // Quantity Controls (+ & -)
                                Row(
                                  children: [
                                    const Text(
                                      'Dispatch Qty:',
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
                                        border: Border.all(color: AppColors.border),
                                      ),
                                      child: Row(
                                        children: [
                                          InkWell(
                                            onTap: () => _updateItemQty(idx, -1),
                                            child: const Padding(
                                              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              child: Icon(Icons.remove, size: 16, color: AppColors.textPrimary),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 48,
                                            child: TextField(
                                              controller: qtyCtrl,
                                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontFamily: 'Inter',
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                              ),
                                              decoration: const InputDecoration(
                                                isDense: true,
                                                border: InputBorder.none,
                                                contentPadding: EdgeInsets.symmetric(vertical: 4),
                                              ),
                                              onChanged: (val) {
                                                final parsed = double.tryParse(val.trim());
                                                setState(() => item.qty = parsed?.isFinite == true ? parsed! : 0);
                                              },
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () => _updateItemQty(idx, 1),
                                            child: const Padding(
                                              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              child: Icon(Icons.add, size: 16, color: AppColors.primary),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),

                                // Optional Remark field
                                TextField(
                                  controller: remarkCtrl,
                                  decoration: InputDecoration(
                                    hintText: 'Remark / Serial number (optional)',
                                    hintStyle: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                                    isDense: true,
                                    filled: true,
                                    fillColor: AppColors.background,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(6),
                                      borderSide: const BorderSide(color: AppColors.border),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(6),
                                      borderSide: const BorderSide(color: AppColors.border),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Generate Challan Button
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade300,
                      disabledForegroundColor: Colors.grey.shade500,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: (_isGenerating || !_canGenerateChallan) ? 0 : 2,
                    ),
                    onPressed: (_isGenerating || !_canGenerateChallan)
                        ? null
                        : () => _generateChallan(pipeline),
                    icon: _isGenerating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.picture_as_pdf_outlined, size: 20),
                    label: Text(
                      _isGenerating
                          ? (widget.existingChallan != null
                              ? 'Updating Challan PDF...'
                              : 'Generating Challan PDF...')
                          : (!_canGenerateChallan
                              ? 'Fill All Required Fields to ${widget.existingChallan != null ? "Update" : "Generate"}'
                              : (widget.existingChallan != null
                                  ? 'Update Delivery Challan'
                                  : 'Generate Delivery Challan')),
                      style: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CircularProgressIndicator(),
          ),
        ),
        error: (err, _) => Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Error loading pipeline: $err'),
        ),
      ),
    );
  }
}
