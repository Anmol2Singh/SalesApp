// lib/features/customers/screens/create_customer_screen.dart
// Includes fuzzy dedupe check before allowing creation

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/router/app_router.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/models/customer.dart';
import '../../../core/services/customer_contact_check.dart';
import '../../../core/router/navigation_memory.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/customers_provider.dart';
import 'package:uuid/uuid.dart';
import '../../../core/providers/connectivity_provider.dart';
import '../../../core/services/offline_queue_service.dart';
import '../../../core/utils/global_click_guard.dart';

class CreateCustomerScreen extends ConsumerStatefulWidget {
  final Customer? baseCustomer;

  const CreateCustomerScreen({super.key, this.baseCustomer});

  @override
  ConsumerState<CreateCustomerScreen> createState() =>
      _CreateCustomerScreenState();
}

class _CreateCustomerScreenState extends ConsumerState<CreateCustomerScreen> {
  final _formKey = GlobalKey<FormState>();
  final _companyNameController = TextEditingController();
  final _contactPersonController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _gstController = TextEditingController();

  bool _isLoading = false;
  String? _checkedName;
  Future<bool>? _nameCheck;
  String? _checkingName;
  bool _isGstRegistered = false;

  bool get _addingProfile => widget.baseCustomer != null;

  @override
  void initState() {
    super.initState();
    _phoneController.text = widget.baseCustomer?.phone ?? '';
  }

  @override
  void dispose() {
    _companyNameController.dispose();
    _contactPersonController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _gstController.dispose();
    super.dispose();
  }

  Future<bool> _checkForDuplicates() {
    final name = _companyNameController.text.trim();
    if (name.length < 3 || name == _checkedName) return Future.value(true);
    if (_checkingName == name && _nameCheck != null) return _nameCheck!;
    _checkingName = name;
    return _nameCheck = _confirmName(name).whenComplete(() {
      if (_checkingName == name) _nameCheck = null;
    });
  }

  Future<bool> _confirmName(String name) async {
    List<Map<String, dynamic>> suggestions;
    try {
      suggestions = await ref.refresh(customerSearchProvider(name).future);
    } catch (_) {
      // The exact phone/email checks are still required before an insert.
      return mounted && _companyNameController.text.trim() == name;
    }
    if (!mounted || _companyNameController.text.trim() != name) return false;
    if (suggestions.isEmpty) {
      _checkedName = name;
      return true;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Similar Customers Found'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The following customers look similar. Would you like to add a product to an existing customer?',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ...suggestions.take(5).map((c) => ListTile(
                  title: Text(
                    c['customer_name'] as String? ??
                        c['company_name'] as String? ??
                        '',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    [c['contact_person'], c['phone']]
                        .where((v) => v != null && v.toString().isNotEmpty)
                        .join(' • '),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  onTap: () => Navigator.pop(context, c['id'] as String?),
                  contentPadding: EdgeInsets.zero,
                )),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'create'),
            child: const Text('Create New Anyway'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Go Back'),
          ),
        ],
      ),
    );
    if (!mounted || _companyNameController.text.trim() != name) return false;
    if (choice == 'create') {
      _checkedName = name;
      return true;
    }
    if (choice != null && choice.isNotEmpty) {
      context.go(AppRoutes.customerDetailPath(choice));
    }
    return false;
  }

  Future<void> _save() async {
    if (_isLoading || !GlobalClickGuard.canClick(cooldownMs: 800)) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    FocusScope.of(context).unfocus();
    try {
      final supabase = ref.read(supabaseClientProvider);
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) throw StateError('Please sign in again to save.');
      final isOnline = ref.read(isOnlineProvider);
      if (!_addingProfile && isOnline) {
        if (!await _checkForDuplicates() || !mounted) return;
        if (!_formKey.currentState!.validate()) return;
      }
      final phone = _phoneController.text.trim();
      final email = _emailController.text.trim();
      final customerName = _companyNameController.text.trim();

      if (!_addingProfile && isOnline) {
        final existing = await findExistingCustomer(
          supabase,
          phone: phone,
          email: email,
        );
        if (!mounted) return;
        if (existing != null &&
            customerPhoneKey(existing['phone']) == customerPhoneKey(phone)) {
          final existingName = existing['company_name'] ??
              existing['customer_name'] ??
              'Existing Customer';
          final existingPh = existing['phone'] ?? phone;

          if (mounted) {
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (ctx) => AlertDialog(
                scrollable: true,
                title: const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.orange),
                    SizedBox(width: 8),
                    Expanded(child: Text('Customer Already Exists')),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'A customer with this mobile number already exists in the system:',
                      style: TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Name: $existingName',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Mobile: $existingPh',
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.textSecondary),
                          ),
                          if (existing['address'] != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Address: ${existing['address']}',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Cannot create duplicate customer with the same mobile number.',
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.red,
                          fontSize: 12),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary),
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.go(AppRoutes.customerDetail
                          .replaceAll(':id', existing['id'] as String));
                    },
                    child: const Text('View Customer',
                        style: TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            );
          }
          return;
        }
        if (existing != null) {
          final existingName = existing['company_name'] ??
              existing['customer_name'] ??
              'Existing Customer';
          if (mounted) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Email Already Exists'),
                content: Text(
                    'A customer with this email address already exists: "$existingName".'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.go(AppRoutes.customerDetail
                          .replaceAll(':id', existing['id'] as String));
                    },
                    child: const Text('View Customer'),
                  ),
                ],
              ),
            );
          }
          return;
        }
      }

      if (!mounted || supabase.auth.currentUser?.id != userId) return;
      final contactPerson = _contactPersonController.text.trim().isEmpty
          ? customerName
          : _contactPersonController.text.trim();

      final data = {
        'customer_name': customerName,
        'company_name': customerName,
        'contact_person': contactPerson,
        'phone': phone.isEmpty ? null : phone,
        'email': email.isEmpty ? null : email,
        'address': _addressController.text.trim().isEmpty
            ? null
            : _addressController.text.trim(),
        'gst_number': _gstController.text.trim().isEmpty
            ? null
            : _gstController.text.trim(),
        'created_by': userId,
      };

      final base = widget.baseCustomer;
      if (base != null) {
        await supabase.from('customers').insert({
          ...data,
          'parent_customer_id': base.id,
        });
        if (!mounted) return;
        ref.invalidate(customerFirmProfilesProvider(base.id));
        if (mounted) Navigator.of(context).pop(true);
        return;
      }

      if (!isOnline) {
        final id = const Uuid().v4();
        data['id'] = id;

        final queue = ref.read(offlineQueueProvider);
        await queue.queueWrite('create_customer', data);
        if (!mounted) return;
        if (ref.read(isOnlineProvider)) queue.processQueue();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Customer created locally. Will sync when online.'),
              backgroundColor: Colors.amber,
            ),
          );
          NavigationMemory.safeBack(context,
              fallbackRoute: AppRoutes.customers);
        }
        return;
      }

      final response =
          await supabase.from('customers').insert(data).select().single();

      final customer = Customer.fromJson(response);

      // The customer insert trigger handles the linked profile. Never clear
      // an existing email with a separate phone-wide update from this form.
      if (!mounted) return;
      // Invalidate list
      ref.invalidate(customersNotifierProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Customer created successfully'),
            backgroundColor: AppColors.success,
          ),
        );
        // Navigate to customer detail to immediately add a pipeline
        context.go(AppRoutes.customerDetail.replaceAll(':id', customer.id));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: ${e.toString()}'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final isAdmin =
        profile?.roles.any((role) => role.canCreateCustomers) ?? false;

    if (!isAdmin) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(_addingProfile ? 'Add Profile' : 'New Customer'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => NavigationMemory.safeBack(context,
                fallbackRoute: AppRoutes.customers),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  size: 48,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Admin Access Required',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Only Admin can directly add customers from the Customers screen. Please add prospects or leads through CRM.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => context.go('/crm/prospects'),
                  icon: const Icon(Icons.people_alt_outlined),
                  label: const Text('Go to CRM Prospects'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_addingProfile ? 'Add Profile' : 'New Customer'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => NavigationMemory.safeBack(context,
              fallbackRoute: AppRoutes.customers),
        ),
        actions: [
          TextButton(
            onPressed: _isLoading ? null : _save,
            child: _isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Save',
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: AppSpacing.pagePadding,
        child: AbsorbPointer(
          absorbing: _isLoading,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeader(title: 'Customer Details'),
                TextFormField(
                  controller: _companyNameController,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _checkedName = null,
                  onFieldSubmitted: (_) {
                    if (!_addingProfile &&
                        !_isLoading &&
                        ref.read(isOnlineProvider)) {
                      _checkForDuplicates();
                    }
                  },
                  decoration: InputDecoration(
                    labelText:
                        _addingProfile ? 'Firm Name *' : 'Customer Name *',
                    hintText: 'e.g. John Doe or ABC Industries',
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Customer name is required'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _contactPersonController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Contact Person (Optional)',
                    hintText: 'Primary contact name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  validator: (v) => null,
                ),
                const SizedBox(height: 20),
                _SectionHeader(title: 'Contact Information'),
                TextFormField(
                  controller: _phoneController,
                  readOnly: _addingProfile,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Phone Number *',
                    helperText:
                        _addingProfile ? 'Shared with the base customer' : null,
                    hintText: '+91 XXXXXXXXXX',
                    prefixIcon: const Icon(Icons.phone_outlined),
                  ),
                  validator: (v) {
                    if (_addingProfile) return null;
                    if (v == null || v.trim().isEmpty) {
                      return 'Phone number is required';
                    }
                    final digits = v.replaceAll(RegExp(r'\D'), '');
                    if (digits.length < 8 ||
                        digits.length > 15 ||
                        !RegExp(r'^\+?[\d\s\-()]+$').hasMatch(v.trim())) {
                      return 'Enter a valid phone number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Email Address (Optional)',
                    hintText: 'contact@company.com',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return null;
                    }
                    if (!RegExp(r'^[\w.+-]+@([\w-]+\.)+[A-Za-z]{2,63}$')
                        .hasMatch(v.trim())) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                _SectionHeader(title: 'Other Details'),
                TextFormField(
                  controller: _addressController,
                  maxLines: 3,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Address *',
                    hintText: 'Full business address',
                    prefixIcon: Padding(
                      padding: EdgeInsets.only(bottom: 40),
                      child: Icon(Icons.location_on_outlined),
                    ),
                    alignLabelWithHint: true,
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Address is required'
                      : null,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Checkbox(
                      value: _isGstRegistered,
                      onChanged: (val) {
                        setState(() {
                          _isGstRegistered = val ?? false;
                          if (!_isGstRegistered) {
                            _gstController.clear();
                          }
                        });
                      },
                    ),
                    const Text(
                      'Is GST Registered?',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _gstController,
                  enabled: _isGstRegistered,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: _isGstRegistered
                        ? 'GST Number *'
                        : 'GST Number (Disabled)',
                    hintText: '22AAAAA0000A1Z5',
                    prefixIcon: const Icon(Icons.receipt_long_outlined),
                  ),
                  validator: (v) {
                    if (_isGstRegistered) {
                      if (v == null || v.trim().isEmpty) {
                        return 'GST Number is required';
                      }
                      if (!RegExp(
                              r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$')
                          .hasMatch(v)) {
                        return 'Enter a valid GSTIN (15 characters)';
                      }
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _save,
                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Create Customer'),
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
