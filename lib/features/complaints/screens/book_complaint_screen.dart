import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../providers/complaints_provider.dart';
import '../data/models/complaint_model.dart';
import '../../../features/customers/providers/customers_provider.dart';
import '../../../core/models/customer.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../core/models/user_role.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/widgets/searchable_dropdown.dart';

class BookComplaintScreen extends ConsumerStatefulWidget {
  const BookComplaintScreen({super.key});

  @override
  ConsumerState<BookComplaintScreen> createState() => _BookComplaintScreenState();
}

class _BookComplaintScreenState extends ConsumerState<BookComplaintScreen> {
  int _currentStep = 0;
  final _searchController = TextEditingController();
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final _addressController = TextEditingController();
  final _sealNumberBeforeController = TextEditingController();
  String _selectedPriority = 'High Priority';
  String? _selectedReplacementReason;
  String? _selectedErrorCode;
  String? _selectedErrorDesc;
  final List<String> _replacementReasons = [
    'Voltage issue',
    'System Warranty over',
    'Other person serviced the system',
  ];
  bool _isSubmitting = false;

  Customer? _selectedCustomer;
  TechnicianInfo? _selectedTechnician;
  final List<String> _selectedProducts = [];
  final List<String> _issuePhotosBase64 = [];
  final ImagePicker _picker = ImagePicker();
  final ScrollController _customerScrollController = ScrollController();

  List<String> _quotationItems = [];
  bool _isLoadingQuotationItems = false;
  final Set<String> _selectedDefectedItems = {};

  @override
  void initState() {
    super.initState();
    _customerScrollController.addListener(_onCustomerScroll);
  }

  void _onCustomerScroll() {
    if (_customerScrollController.hasClients &&
        _customerScrollController.position.pixels >=
            _customerScrollController.position.maxScrollExtent - 200) {
      ref.read(serviceCustomersNotifierProvider.notifier).load();
    }
  }

  @override
  void dispose() {
    _customerScrollController.dispose();
    _searchController.dispose();
    _titleController.dispose();
    _descController.dispose();
    _addressController.dispose();
    _sealNumberBeforeController.dispose();
    super.dispose();
  }

  void _onCustomerSelected(Customer customer) {
    setState(() {
      _selectedCustomer = customer;
      _addressController.text = customer.address ?? '';
      _selectedProducts.clear();
      _selectedDefectedItems.clear();
      _quotationItems.clear();
    });
  }

  void _onProductSelected(String productName, bool isSelected) {
    setState(() {
      if (isSelected) {
        _selectedProducts.clear();
        _selectedProducts.add(productName);
        _selectedDefectedItems.clear();
        _loadQuotationItems(productName);
      } else {
        _selectedProducts.remove(productName);
        _selectedDefectedItems.clear();
        _quotationItems.clear();
      }
    });
  }

  Future<void> _loadQuotationItems(String productName) async {
    setState(() {
      _isLoadingQuotationItems = true;
      _quotationItems.clear();
    });

    try {
      final customerId = _selectedCustomer?.id ?? '';
      final customerName = _selectedCustomer?.companyName ?? _selectedCustomer?.customerName ?? '';
      final customerPhone = _selectedCustomer?.phone ?? '';
      final supabase = ref.read(supabaseClientProvider);
      final Set<String> items = {};

      void extractFromLineItems(dynamic lineItems) {
        if (lineItems is List) {
          for (final it in lineItems) {
            if (it is Map) {
              final desc = (it['description'] ?? it['item_name'] ?? it['name'] ?? '').toString().trim();
              if (desc.isNotEmpty) {
                final qty = it['qty'] ?? it['quantity'];
                final label = (qty != null && qty.toString().isNotEmpty && qty.toString() != '1' && qty.toString() != '0')
                    ? '$desc (Qty: $qty)'
                    : desc;
                items.add(label);
              }
            } else if (it != null && it.toString().trim().isNotEmpty) {
              items.add(it.toString().trim());
            }
          }
        }
      }

      // 1. From Old Customer Data in Notes
      final customerNotes = _selectedCustomer?.notes ?? '';
      if (customerNotes.contains('[OLD_CUSTOMER_DATA:')) {
        try {
          final sIdx = customerNotes.indexOf('[OLD_CUSTOMER_DATA:') + '[OLD_CUSTOMER_DATA:'.length;
          final eIdx = customerNotes.lastIndexOf(']');
          if (eIdx > sIdx) {
            final jsonStr = customerNotes.substring(sIdx, eIdx).trim();
            final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
            final prods = decoded['products'] as List? ?? [];
            for (final p in prods) {
              final pName = (p['name'] as String? ?? '').trim();
              if (productName.isEmpty || pName.toLowerCase() == productName.trim().toLowerCase()) {
                final pItems = p['items'] as List? ?? [];
                for (final it in pItems) {
                  String str = '';
                  if (it is Map) {
                    final n = (it['name'] ?? it['item_name'] ?? '').toString().trim();
                    final q = it['qty'] ?? it['quantity'];
                    str = (q != null && q.toString().isNotEmpty) ? '$n (Qty: $q)' : n;
                  } else {
                    str = it.toString().trim();
                  }
                  if (str.isNotEmpty) items.add(str);
                }
              }
            }
          }
        } catch (_) {}
      }

      // 2. Fetch directly from quotations table matching customer_name
      if (customerName.isNotEmpty) {
        try {
          final quotesByName = await supabase
              .from('quotations')
              .select('line_items')
              .ilike('customer_name', customerName)
              .order('created_at', ascending: false);

          for (final q in (quotesByName as List? ?? [])) {
            extractFromLineItems(q['line_items']);
          }
        } catch (e) {
          debugPrint('Error fetching quotations by name: $e');
        }
      }

      // 3. Fetch quotations by phone if available
      if (customerPhone.isNotEmpty) {
        try {
          final cleanPhone = customerPhone.replaceAll(RegExp(r'\D'), '');
          final quotesByPhone = await supabase
              .from('quotations')
              .select('line_items')
              .or('customer_phone.eq.$customerPhone,customer_phone.ilike.%$cleanPhone%')
              .order('created_at', ascending: false);

          for (final q in (quotesByPhone as List? ?? [])) {
            extractFromLineItems(q['line_items']);
          }
        } catch (_) {}
      }

      // 4. Fetch via sales_pipelines linked to this customer
      if (customerId.isNotEmpty) {
        try {
          final pipelinesRes = await supabase
              .from('sales_pipelines')
              .select('id')
              .eq('customer_id', customerId);

          final List<String> pids = [];
          for (final row in (pipelinesRes as List? ?? [])) {
            final id = row['id'] as String?;
            if (id != null && id.isNotEmpty) pids.add(id);
          }

          if (pids.isNotEmpty) {
            final quotesRes = await supabase
                .from('quotations')
                .select('line_items')
                .inFilter('pipeline_id', pids)
                .order('created_at', ascending: false);

            for (final q in (quotesRes as List? ?? [])) {
              extractFromLineItems(q['line_items']);
            }
          }
        } catch (e) {
          debugPrint('Error fetching quotation line items via pipeline: $e');
        }
      }

      if (mounted) {
        setState(() {
          _quotationItems = items.toList();
          _isLoadingQuotationItems = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingQuotationItems = false);
      }
    }
  }

  void _showImagePreviewDialog(String imageStr) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: SizedBox.expand(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  panEnabled: true,
                  minScale: 0.8,
                  maxScale: 5.0,
                  child: Center(
                    child: imageStr.startsWith('http')
                        ? Image.network(imageStr, fit: BoxFit.contain)
                        : Image.memory(
                            base64Decode(imageStr.substring(imageStr.indexOf(',') + 1)),
                            fit: BoxFit.contain,
                          ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: SafeArea(
                  child: CircleAvatar(
                    backgroundColor: Colors.black.withValues(alpha: 0.6),
                    child: IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPhotoSourceSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Add Issue Photo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Color(0xFF6D28D9)),
              title: const Text('Take Photo with Camera'),
              onTap: () {
                Navigator.pop(ctx);
                _pickIssuePhoto(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Color(0xFF6D28D9)),
              title: const Text('Choose Photos from Gallery'),
              onTap: () {
                Navigator.pop(ctx);
                _pickIssuePhoto(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickIssuePhoto(ImageSource source) async {
    try {
      if (source == ImageSource.gallery) {
        final List<XFile> photos = await _picker.pickMultiImage(imageQuality: 70);
        if (photos.isNotEmpty) {
          for (final photo in photos) {
            final bytes = await photo.readAsBytes();
            final base64Str = base64Encode(bytes);
            _issuePhotosBase64.add('data:image/jpeg;base64,$base64Str');
          }
          setState(() {});
        }
      } else {
        final XFile? photo = await _picker.pickImage(source: source, imageQuality: 70);
        if (photo != null) {
          final bytes = await photo.readAsBytes();
          final base64Str = base64Encode(bytes);
          setState(() {
            _issuePhotosBase64.add('data:image/jpeg;base64,$base64Str');
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error picking image: $e')),
        );
      }
    }
  }

  void _submitComplaint() async {
    final profile = ref.read(currentProfileProvider);
    final isTech = profile?.primaryRole == UserRole.technician;

    if (_selectedCustomer == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a customer first')),
      );
      return;
    }

    if (isTech && profile != null) {
      _selectedTechnician = TechnicianInfo(
        id: profile.id,
        name: profile.fullName,
        avatarUrl: '',
        status: 'Available',
        distance: '0km',
        activeTasksCount: 0,
        rating: 4.9,
      );
    }

    if (_selectedTechnician == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please assign a technician before booking the complaint.')),
      );
      return;
    }

    if (_titleController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a Complaint Title (Compulsory)')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    List<String> finalUrls = [];
    try {
      final supabase = ref.read(supabaseClientProvider);
      finalUrls = await StorageService.uploadMultipleImages(
        supabase: supabase,
        base64OrPaths: _issuePhotosBase64,
        folder: 'issue_photos',
      );
    } catch (_) {}

    final ticketNum = await generateNextTicketNumber(ref);
    final chosenProduct = _selectedProducts.isNotEmpty ? _selectedProducts.first : null;
    final fullTitle = chosenProduct != null
        ? '$chosenProduct - ${_titleController.text.trim()}'
        : _titleController.text.trim();

    final baseDesc = _descController.text.trim();
    String fullDescription = baseDesc;
    if (_selectedDefectedItems.isNotEmpty) {
      fullDescription = 'Defected Product(s) / Component(s):\n• ${_selectedDefectedItems.join("\n• ")}\n\n$fullDescription';
    }
    if (_selectedReplacementReason != null) {
      fullDescription = 'Reason for part replacement: $_selectedReplacementReason\n\n$fullDescription';
    }

    final updatedAddress = _addressController.text.trim().isEmpty
        ? (_selectedCustomer!.address ?? '')
        : _addressController.text.trim();

    // Cross-sync address to customers table if changed
    try {
      if (updatedAddress.isNotEmpty && updatedAddress != _selectedCustomer!.address) {
        final supabase = ref.read(supabaseClientProvider);
        await supabase.from('customers').update({
          'address': updatedAddress,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', _selectedCustomer!.id);
        ref.invalidate(serviceCustomersNotifierProvider);
        ref.invalidate(customersNotifierProvider);
      }
    } catch (_) {}

    final newComplaint = Complaint(
      id: Uuid().v4(),
      ticketNumber: ticketNum,
      customerId: _selectedCustomer!.id,
      customerName: _selectedCustomer!.companyName,
      customerPhone: _selectedCustomer!.phone ?? '',
      customerAddress: updatedAddress,
      productName: chosenProduct,
      hasActiveAmc: true,
      amcExpiry: 'Active Contract',
      priority: _selectedPriority,
      title: fullTitle,
      description: fullDescription,
      status: 'assigned',
      source: (profile?.primaryRole == UserRole.customer) ? 'customer' : 'staff',
      technicianId: _selectedTechnician!.id,
      technicianName: _selectedTechnician!.name,
      tatRemaining: '24h TAT',
      beforeImageUrl: finalUrls.isNotEmpty ? finalUrls.join('|||') : null,
      errorCode: _selectedErrorCode,
      errorDescription: _selectedErrorDesc,
      sealNumberBefore: _sealNumberBeforeController.text.trim().isEmpty
          ? null
          : _sealNumberBeforeController.text.trim(),
      createdAt: DateTime.now(),
    );

    await ref.read(complaintsProvider.notifier).addComplaint(newComplaint);

    if (mounted) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Complaint ${newComplaint.ticketNumber} booked successfully!'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(serviceCustomersNotifierProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'Book New Complaint',
          style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: const Color(0xFF6D28D9),
        elevation: 0,
      ),
      body: Column(
        children: [
          // Stepper Header
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
            color: const Color(0xFF6D28D9),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStepCircle(0, 'Customer'),
                _buildStepLine(0),
                _buildStepCircle(1, 'Issue Details'),
                _buildStepLine(1),
                _buildStepCircle(2, 'Submit'),
              ],
            ),
          ),

          Expanded(
            child: _currentStep == 0
                ? _buildCustomerSelectionStep(customersAsync)
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16.0),
                    child: _buildCurrentStepContent(customersAsync),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 10,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Row(
          children: [
            if (_currentStep > 0)
              OutlinedButton(
                onPressed: () => setState(() => _currentStep--),
                child: const Text('Back'),
              ),
            const Spacer(),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6D28D9),
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _isSubmitting
                  ? null
                  : () {
                      if (_currentStep == 0 && _selectedCustomer == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Please select a customer from the list')),
                        );
                        return;
                      }
                      if (_currentStep == 1 && _titleController.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Complaint Title is required')),
                        );
                        return;
                      }
                      if (_currentStep < 2) {
                        setState(() => _currentStep++);
                      } else {
                        _submitComplaint();
                      }
                    },
              child: _isSubmitting
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : Text(
                      _currentStep == 2 ? 'Confirm & Book Ticket' : 'Next Step',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

  Widget _buildStepCircle(int step, String label) {
    final isDone = _currentStep > step;
    final isCurrent = _currentStep == step;

    return Column(
      children: [
        CircleAvatar(
          radius: 14,
          backgroundColor: isCurrent ? Colors.white : (isDone ? const Color(0xFF10B981) : Colors.white30),
          child: isDone
              ? const Icon(Icons.check, size: 16, color: Colors.white)
              : Text(
                  '${step + 1}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isCurrent ? const Color(0xFF6D28D9) : Colors.white,
                  ),
                ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            color: isCurrent ? Colors.white : Colors.white70,
            fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ],
    );
  }

  Widget _buildStepLine(int step) {
    return Expanded(
      child: Container(
        height: 2,
        margin: const EdgeInsets.only(bottom: 16),
        color: _currentStep > step ? const Color(0xFF10B981) : Colors.white30,
      ),
    );
  }

  Widget _buildCustomerSelectionStep(AsyncValue<List<Customer>> customersAsync) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Select Customer',
                style: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
              ),
              Consumer(
                builder: (context, ref, _) {
                  final totalCount = ref.watch(serviceCustomersNotifierProvider.notifier).totalCount;
                  final displayCount = totalCount > 0 ? totalCount : (customersAsync.valueOrNull?.length ?? 0);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6D28D9).withOpacity(0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$displayCount Customers',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6D28D9)),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _searchController,
            onChanged: (v) {
              setState(() {});
              ref.read(serviceCustomersNotifierProvider.notifier).search(v);
            },
            decoration: InputDecoration(
              hintText: 'Search by company name, person or phone...',
              hintStyle: const TextStyle(fontSize: 13, color: Colors.grey),
              prefixIcon: const Icon(Icons.search, size: 20, color: Color(0xFF6D28D9)),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                        ref.read(serviceCustomersNotifierProvider.notifier).search('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFF6D28D9), width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: customersAsync.when(
              data: (customers) {
                final query = _searchController.text.toLowerCase().trim();
                final filtered = customers.where((c) {
                  final name = c.companyName.toLowerCase();
                  final contact = (c.contactPerson ?? '').toLowerCase();
                  final phone = (c.phone ?? '').toLowerCase();
                  return name.contains(query) || contact.contains(query) || phone.contains(query);
                }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.search_off, size: 40, color: Colors.grey.shade400),
                        const SizedBox(height: 8),
                        Text(
                          query.isEmpty ? 'No customers found.' : 'No customer matches "$query"',
                          style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  controller: _customerScrollController,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final customer = filtered[index];
                    final isSelected = _selectedCustomer?.id == customer.id;

                    return GestureDetector(
                      onTap: () => _onCustomerSelected(customer),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isSelected ? const Color(0xFFFAF5FF) : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected ? const Color(0xFF6D28D9) : Colors.grey.shade200,
                            width: isSelected ? 1.5 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.02),
                              blurRadius: 3,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: isSelected ? const Color(0xFF6D28D9) : const Color(0xFFF1F5F9),
                              child: Text(
                                customer.companyName.isNotEmpty ? customer.companyName.substring(0, 1).toUpperCase() : 'C',
                                style: TextStyle(
                                  color: isSelected ? Colors.white : const Color(0xFF475569),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    customer.companyName,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                      fontSize: 13,
                                      color: isSelected ? const Color(0xFF6D28D9) : const Color(0xFF1E293B),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      if (customer.phone != null && customer.phone!.isNotEmpty) ...[
                                        Icon(Icons.phone_outlined, size: 11, color: Colors.grey.shade600),
                                        const SizedBox(width: 3),
                                        Text(customer.phone!, style: TextStyle(color: Colors.grey.shade600, fontSize: 11)),
                                        const SizedBox(width: 8),
                                      ],
                                      if (customer.address != null && customer.address!.isNotEmpty)
                                        Expanded(
                                          child: Text(
                                            customer.address!,
                                            style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (isSelected)
                              const Icon(Icons.check_circle_rounded, color: Color(0xFF6D28D9), size: 20),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFF6D28D9))),
              error: (e, _) => Center(child: Text('Failed to load customers: $e', style: const TextStyle(fontSize: 12))),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentStepContent(AsyncValue<List<Customer>> customersAsync) {
    if (_currentStep == 0) {
      return _buildCustomerSelectionStep(customersAsync);
    } else if (_currentStep == 1) {
      final customerId = _selectedCustomer?.id ?? '';
      final purchasedAsync = ref.watch(customerPurchasedProductsProvider(customerId));

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Customer Banner (Item 3)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF6D28D9).withOpacity(0.2)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.02),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6D28D9).withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.person_outline, color: Color(0xFF6D28D9), size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _selectedCustomer?.companyName ?? _selectedCustomer?.customerName ?? 'Customer',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      if (_selectedCustomer?.phone != null && _selectedCustomer!.phone!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Phone: ${_selectedCustomer!.phone!}',
                          style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: Colors.grey),
                        ),
                      ],
                      if (_selectedCustomer?.address != null && _selectedCustomer!.address!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          _selectedCustomer!.address!,
                          style: const TextStyle(fontFamily: 'Inter', fontSize: 11, color: Colors.grey),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _currentStep = 0),
                  child: const Text('Change', style: TextStyle(fontSize: 12, color: Color(0xFF6D28D9), fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),

          const Text('Issue Details', style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),

          // Purchased Products List
          const Text('Select Purchased Product with Issue:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 8),
          purchasedAsync.when(
            data: (purchasedList) {
              if (purchasedList.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: Color(0xFFD97706), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'No purchased products found for ${_selectedCustomer?.companyName ?? _selectedCustomer?.customerName ?? 'this customer'}.',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF92400E), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 6,
                children: purchasedList.map((p) {
                  final isSelected = _selectedProducts.contains(p);
                  return FilterChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.verified, size: 14, color: Color(0xFF10B981)),
                        const SizedBox(width: 4),
                        Text(p),
                      ],
                    ),
                    selected: isSelected,
                    selectedColor: const Color(0xFF6D28D9),
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : Colors.black87,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (val) => _onProductSelected(p, val),
                  );
                }).toList(),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFF6D28D9))),
            error: (e, _) => Text('Error loading purchased products: $e'),
          ),

          // Quotation Items / Defected Product Selection (Item 4)
          if (_selectedProducts.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF6D28D9).withOpacity(0.25)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.02),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.checklist_rtl_rounded, color: Color(0xFF6D28D9), size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Quotation Items / Defected Component(s)',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ),
                      if (_selectedDefectedItems.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDE9FE),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${_selectedDefectedItems.length} selected',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF6D28D9),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Select which component(s) from the quotation have defects (multi-select allowed):',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 10),
                  if (_isLoadingQuotationItems)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(color: Color(0xFF6D28D9), strokeWidth: 2),
                      ),
                    )
                  else if (_quotationItems.isEmpty)
                    const Text('No quotation items found for this product.', style: TextStyle(color: Colors.grey, fontSize: 12))
                  else ...[
                    ..._quotationItems.map((item) {
                      final isChecked = _selectedDefectedItems.contains(item);
                      return CheckboxListTile(
                        value: isChecked,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        activeColor: const Color(0xFF6D28D9),
                        title: Text(
                          item,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: isChecked ? FontWeight.bold : FontWeight.normal,
                            color: isChecked ? const Color(0xFF6D28D9) : const Color(0xFF1E293B),
                          ),
                        ),
                        onChanged: (bool? val) {
                          setState(() {
                            if (val == true) {
                              _selectedDefectedItems.add(item);
                            } else {
                              _selectedDefectedItems.remove(item);
                            }
                          });
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          TextField(
            controller: _titleController,
            decoration: InputDecoration(
              labelText: 'Complaint Title / Category *',
              hintText: 'e.g. Heating failure, Pressure Leak, Inverter Error',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 14),

          // Searchable Error Code Dropdown
          Builder(
            builder: (context) {
              final errorCodes = ref.watch(errorCodesProvider);
              return SearchableDropdown<ErrorCodeItem>(
                label: 'Error Code (Optional)',
                value: _selectedErrorCode != null
                    ? errorCodes.cast<ErrorCodeItem?>().firstWhere((e) => e?.code == _selectedErrorCode, orElse: () => null)
                    : null,
                items: errorCodes,
                itemLabel: (e) => '${e.code} - ${e.description}',
                onChanged: (item) {
                  setState(() {
                    _selectedErrorCode = item?.code;
                    _selectedErrorDesc = item?.description;
                  });
                },
                decoration: InputDecoration(
                  labelText: 'Error Code (Optional)',
                  hintText: 'Search or select error code (e.g. E01)',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  prefixIcon: const Icon(Icons.code_rounded, color: Color(0xFF6D28D9)),
                ),
              );
            },
          ),
          const SizedBox(height: 14),

          // Seal Number (Before Service)
          TextField(
            controller: _sealNumberBeforeController,
            decoration: InputDecoration(
              labelText: 'Seal Number (Before Service) - Optional',
              hintText: 'e.g. SL-9042',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFF6D28D9)),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _selectedReplacementReason,
            decoration: InputDecoration(
              labelText: 'Reason for Part Replacement',
              hintText: 'Select reason if replacement required',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              prefixIcon: const Icon(Icons.build_circle_outlined, color: Color(0xFF6D28D9)),
            ),
            items: _replacementReasons
                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                .toList(),
            onChanged: (val) {
              setState(() => _selectedReplacementReason = val);
            },
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _descController,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: 'Detailed Problem Description',
              hintText: 'Describe error codes, symptoms or customer notes...',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 16),

          // Issue Photos Picker
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Issue Photos (${_issuePhotosBase64.length})',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (_issuePhotosBase64.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.add_a_photo_outlined, size: 16),
                  label: const Text('Add More'),
                  onPressed: _showPhotoSourceSheet,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_issuePhotosBase64.isEmpty) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF6D28D9),
                side: const BorderSide(color: Color(0xFF6D28D9)),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: const Icon(Icons.add_a_photo_outlined, size: 20),
              label: const Text('Add Issue Photos (Camera / Gallery)', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: _showPhotoSourceSheet,
            ),
          ] else ...[
            SizedBox(
              height: 110,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _issuePhotosBase64.length + 1,
                itemBuilder: (context, idx) {
                  if (idx == _issuePhotosBase64.length) {
                    return InkWell(
                      onTap: _showPhotoSourceSheet,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 90,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF6D28D9).withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF6D28D9).withOpacity(0.3)),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_a_photo, color: Color(0xFF6D28D9), size: 24),
                            SizedBox(height: 4),
                            Text('Add More', style: TextStyle(color: Color(0xFF6D28D9), fontSize: 11, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    );
                  }

                  final photoStr = _issuePhotosBase64[idx];
                  return Stack(
                    children: [
                      GestureDetector(
                        onTap: () => _showImagePreviewDialog(photoStr),
                        child: Container(
                          width: 100,
                          height: 100,
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: photoStr.startsWith('http')
                                ? Image.network(photoStr, fit: BoxFit.cover)
                                : Image.memory(
                                    base64Decode(photoStr.substring(photoStr.indexOf(',') + 1)),
                                    fit: BoxFit.cover,
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 12,
                        child: GestureDetector(
                          onTap: () => setState(() => _issuePhotosBase64.removeAt(idx)),
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close, color: Colors.white, size: 14),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 16),

          const Text('Priority Level', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['High Priority', 'Medium Priority', 'Low Priority'].map((p) {
              final isSelected = _selectedPriority == p;
              return ChoiceChip(
                label: Text(p),
                selected: isSelected,
                selectedColor: const Color(0xFF6D28D9),
                labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black),
                onSelected: (val) {
                  if (val) setState(() => _selectedPriority = p);
                },
              );
            }).toList(),
          ),
        ],
      );
    } else {
      final profile = ref.watch(currentProfileProvider);
      final isTech = profile?.primaryRole == UserRole.technician;

      if (isTech && profile != null && _selectedTechnician == null) {
        _selectedTechnician = TechnicianInfo(
          id: profile.id,
          name: profile.fullName,
          avatarUrl: '',
          status: 'Available',
          distance: '0km',
          activeTasksCount: 0,
          rating: 4.9,
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Address & Service Location', style: TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'Auto-fetched from customer profile. Edit below if service is at a different address:',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _addressController,
            decoration: InputDecoration(
              labelText: 'Service Location Address',
              hintText: 'Enter address...',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 16),

          if (isTech) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF6D28D9).withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF6D28D9).withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.shield_outlined, color: Color(0xFF6D28D9)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Technician Direct Booking', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF6D28D9))),
                        Text('Assigned automatically to you (${profile?.fullName ?? "Technician"}).', style: const TextStyle(fontSize: 12, color: Colors.black87)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            const Text('Assign Technician (Required) *', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 6),
            ref.watch(availableTechniciansProvider).when(
              data: (techs) {
                if (techs.isEmpty) {
                  return const Text('No technicians found. Please add a technician in Technicians section.', style: TextStyle(color: Colors.red, fontSize: 12));
                }
                return SearchableDropdown<TechnicianInfo>(
                  label: 'Select Technician for Dispatch *',
                  value: _selectedTechnician,
                  items: techs,
                  itemLabel: (t) => '${t.name} (${t.status})',
                  itemSubtitle: (t) => t.phone != null ? 'Phone: ${t.phone}' : null,
                  onChanged: (val) {
                    setState(() => _selectedTechnician = val);
                  },
                  decoration: InputDecoration(
                    labelText: 'Select Technician for Dispatch *',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFF6D28D9))),
              error: (e, _) => Text('Error loading technicians: $e'),
            ),
          ],

          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Complaint Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const Divider(),
                Text('Customer: ${_selectedCustomer?.companyName ?? "-"}'),
                Text('Phone: ${_selectedCustomer?.phone ?? "-"}'),
                Text('Address: ${_addressController.text}'),
                Text('Assigned Tech: ${_selectedTechnician?.name ?? "Not Selected"}'),
                Text('Selected Products: ${_selectedProducts.isEmpty ? "All Products" : _selectedProducts.join(", ")}'),
                if (_selectedDefectedItems.isNotEmpty)
                  Text('Defected Product(s) / Items: ${_selectedDefectedItems.join(", ")}'),
                Text('Priority: $_selectedPriority'),
                Text('Issue: ${_titleController.text.isEmpty ? "General Service Request" : _titleController.text}'),
              ],
            ),
          ),
        ],
      );
    }
  }
}
