import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:salesapp/features/customer_app/data/models/data_models.dart';
import 'package:salesapp/features/customer_app/data/models/amc_coverage.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide OtpChannel;
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salesapp/core/services/auth_service.dart';
import 'package:salesapp/core/services/customer_contact_check.dart';
import 'package:salesapp/features/customer_app/data/providers/admin_impersonation_provider.dart';

abstract class AuthRepository {
  Stream<String?> get authStateChanges;
  String? get currentUid;
  Future<void> sendOtp(String phone, [OtpChannel channel = OtpChannel.sms]);
  Future<bool> verifyOtp(String otp);
  Future<void> logout();
  Future<Map<String, dynamic>> getUserProfile();
  Future<void> updateProfile({
    required String name,
    required String email,
    required List<String> addresses,
  });
}

abstract class CustomerRepository {
  Future<List<Product>> getProducts();
  Future<List<Product>> getAdvertisementProducts();
  Future<List<ServiceRequest>> getServiceRequests();
  Future<List<Invoice>> getInvoices();
  Future<Technician> getTechnician(String techId);
  Stream<Technician> listenToTechnicianLocation(String techId);
  Future<List<SupportTicket>> getSupportTickets();
  Future<void> createServiceRequest(ServiceRequest request);
  Future<void> createSupportTicket(SupportTicket ticket);
  Future<void> addSupportMessage(String ticketId, String text, bool isUser);
  Future<void> payInvoice(String invoiceId);
  Future<void> renewAmc(String productId);
  Future<void> requestAmc({required String packageTitle, String? productId});
  Future<void> requestAmcService({required String productId, String? pipelineId});
  Future<List<Map<String, dynamic>>> getActivityLogs();
  Future<String> resolveCustomerId();
}

class MockAuthRepository implements AuthRepository {
  final _controller = StreamController<String?>.broadcast();
  String? _uid;
  String? _pendingPhone;

  @override
  Stream<String?> get authStateChanges {
    final controller = StreamController<String?>();
    controller.add(_uid);

    final subscription = _controller.stream.listen(
      (val) => controller.add(val),
      onError: (err) => controller.addError(err),
      onDone: () => controller.close(),
    );

    controller.onCancel = () {
      subscription.cancel();
    };

    return controller.stream;
  }

  @override
  String? get currentUid => _uid;

  @override
  Future<void> sendOtp(String phone, [OtpChannel channel = OtpChannel.sms]) async {
    _pendingPhone = phone;
    await AuthService().requestOtp(phone: phone, channel: channel);
  }

  @override
  Future<bool> verifyOtp(String otp) async {
    if (_pendingPhone == null) {
      throw Exception('Phone number not set. Please request OTP again.');
    }
    final isValid = AuthService().verifyOtp(phone: _pendingPhone!, enteredOtp: otp);
    if (isValid) {
      _uid = 'mock_user_123';
      _controller.add(_uid);
      return true;
    }
    return false;
  }

  @override
  Future<void> logout() async {
    _uid = null;
    _pendingPhone = null;
    _controller.add(null);
  }

  @override
  Future<Map<String, dynamic>> getUserProfile() async {
    return {
      'name': 'Jane Doe',
      'phone': _pendingPhone ?? '+91 99999 99999',
      'email': 'jane.doe@example.com',
      'avatarUrl': 'https://api.dicebear.com/7.x/adventurer/svg?seed=Jane',
      'savedAddresses': [
        'Flat 402, Radiant Heights, Sector 15, Dwarka, Delhi - 110075',
        'IZYHEAT Office, Block B, Industrial Area Phase I, Noida - 201301',
      ],
      'preferenceSettings': {'push': true, 'sms': true, 'email': false},
    };
  }

  @override
  Future<void> updateProfile({
    required String name,
    required String email,
    required List<String> addresses,
  }) async {
    await Future.delayed(const Duration(milliseconds: 800));
  }
}

String _getDefaultProductImage(String category) {
  return '';
}

class MockCustomerRepository implements CustomerRepository {
  final List<Product> _mockProducts = [
    Product(
      productId: 'prod_1',
      productName: 'IZYHeat Solar Water Heater (100L)',
      modelNumber: 'IZY-SWH-100',
      imageUrl: _getDefaultProductImage('boiler'),
      purchasedDate: DateTime.now().subtract(const Duration(days: 45)),
      sellerName: 'Apex Solar Solutions',
      amountPaid: 1200.00,
      currencyCode: 'USD',
      warrantyExpiryDate: DateTime.now().add(const Duration(days: 320)),
      amcStatus: 'active',
      amcExpiryDate: DateTime.now().add(const Duration(days: 120)),
      serialNumber: 'SN-BLR800-98319',
      category: 'boiler',
    ),
    Product(
      productId: 'prod_2',
      productName: 'IZYFlow Heat Pump',
      modelNumber: 'IZY-HP-500e',
      imageUrl: _getDefaultProductImage('heat_pump'),
      purchasedDate: DateTime.now().subtract(const Duration(days: 800)),
      sellerName: 'Apex Solar Solutions',
      amountPaid: 3200.00,
      currencyCode: 'USD',
      warrantyExpiryDate: DateTime.now().subtract(const Duration(days: 70)),
      amcStatus: 'expired',
      amcExpiryDate: DateTime.now().subtract(const Duration(days: 15)),
      serialNumber: 'SN-HP500-24108',
      category: 'heat_pump',
    ),
    Product(
      productId: 'prod_3',
      productName: 'IZYTemp Smart Thermostat',
      modelNumber: 'IZY-THR-10',
      imageUrl: _getDefaultProductImage('thermostat'),
      purchasedDate: DateTime.now().subtract(const Duration(days: 120)),
      sellerName: 'IZYHEAT Store Delhi',
      amountPaid: 249.99,
      currencyCode: 'USD',
      warrantyExpiryDate: DateTime.now().add(const Duration(days: 610)),
      amcStatus: 'none',
      serialNumber: 'SN-THR10-754123',
      category: 'thermostat',
    ),
  ];

  final List<ServiceRequest> _requests = [
    ServiceRequest(
      requestId: 'req_101',
      customerId: 'mock_user_123',
      productId: 'prod_1',
      problemCode: 'IZY-BLR-20260601-3829',
      issueCategory: 'Annual Service',
      issueDescription:
          'Scheduled annual preventative maintenance contract checkup.',
      photoUrls: [],
      scheduledDate: DateTime.now().subtract(const Duration(days: 35)),
      timeSlot: '10–12 PM',
      technicianId: 'tech_1',
      status: 'completed',
      warrantyStatus: 'Under Warranty',
      amcStatus: 'AMC Active',
      customerLocation: {'latitude': 28.5921, 'longitude': 77.0463},
      customerAddress: {
        'flat': 'Flat 402, Radiant Heights',
        'street': 'Sector 15, Dwarka',
        'city': 'Delhi',
        'pincode': '110075',
        'country': 'India',
      },
      createdAt: DateTime.now().subtract(const Duration(days: 36)),
    ),
    ServiceRequest(
      requestId: 'req_102',
      customerId: 'mock_user_123',
      productId: 'prod_2',
      problemCode: 'IZY-HP-20260707-4821',
      issueCategory: 'Leak Detected',
      issueDescription:
          'There is water dripping from the main outer radiator valve unit.',
      photoUrls: const [],
      scheduledDate: DateTime.now(), // Today
      timeSlot: '2–5 PM',
      technicianId: 'tech_1',
      status: 'in_progress', // Active tracking!
      warrantyStatus: 'Warranty Expired',
      amcStatus: 'AMC Expired',
      customerLocation: {'latitude': 28.5921, 'longitude': 77.0463},
      customerAddress: {
        'flat': 'Flat 402, Radiant Heights',
        'street': 'Sector 15, Dwarka',
        'city': 'Delhi',
        'pincode': '110075',
        'country': 'India',
      },
      createdAt: DateTime.now().subtract(const Duration(hours: 4)),
    ),
  ];

  final List<Invoice> _invoices = [
    Invoice(
      invoiceId: 'inv_201',
      customerId: 'mock_user_123',
      requestId: 'req_101',
      title: 'Annual Service Maintenance Contract',
      date: DateTime.now().subtract(const Duration(days: 35)),
      dueDate: DateTime.now().subtract(const Duration(days: 20)),
      amount: 150.00,
      status: 'paid',
      lineItems: [
        {'name': 'Preventative Service Labor', 'qty': 1, 'price': 100.00},
        {'name': 'HVAC Filter Replacements', 'qty': 2, 'price': 25.00},
      ],
    ),
    Invoice(
      invoiceId: 'inv_202',
      customerId: 'mock_user_123',
      requestId: 'req_102',
      title: 'Boiler Pipe Leak Repair',
      date: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 15)),
      amount: 285.50,
      status: 'unpaid',
      lineItems: [
        {'name': 'Emergency Call-out charge', 'qty': 1, 'price': 75.00},
        {'name': 'Valve and Gasket Seal Kits', 'qty': 1, 'price': 60.50},
        {'name': 'Copper Pipe & Welding Labor', 'qty': 1, 'price': 150.00},
      ],
    ),
  ];

  final List<SupportTicket> _tickets = [
    SupportTicket(
      ticketId: 'tkt_301',
      customerId: 'mock_user_123',
      subject: 'Pressure drops on eco boiler',
      description:
          'The pressure gauge drops from 2 bar to 0.5 bar daily even after manual refill.',
      status: 'open',
      createdAt: DateTime.now().subtract(const Duration(days: 2)),
      messages: [
        {
          'sender': 'user',
          'text': 'The pressure drops constantly. Should I turn it off?',
          'timestamp': DateTime.now()
              .subtract(const Duration(days: 2))
              .toIso8601String(),
        },
        {
          'sender': 'agent',
          'text':
              'Hello Jane. Please check if there are any visual leaks under the radiator valves. We have registered a ticket, and an agent will call you shortly.',
          'timestamp': DateTime.now()
              .subtract(const Duration(days: 2, hours: 23))
              .toIso8601String(),
        },
      ],
    ),
  ];

  final Technician _mockTech = Technician(
    techId: 'tech_1',
    name: 'Marcus Vance',
    phone: '+919876543210',
    avatarUrl: 'https://api.dicebear.com/7.x/avataaars/svg?seed=Marcus',
    vehicleInfo: 'Ford Transit - TX9082',
    rating: 4.8,
    currentLocation: {
      'latitude': 28.6015,
      'longitude': 77.0392,
    }, // Near Dwarka Sector 15
    isOnline: true,
  );

  @override
  Future<List<Product>> getProducts() async {
    await Future.delayed(const Duration(milliseconds: 500));
    return _mockProducts;
  }

  @override
  Future<List<Product>> getAdvertisementProducts() async {
    await Future.delayed(const Duration(milliseconds: 500));
    return [
      Product(
        productId: 'adv_1',
        productName: 'IZYRadiator Plus',
        modelNumber: 'IZY-RAD-V1',
        imageUrl: 'assets/images/radiator_placeholder.jpg',
        purchasedDate: DateTime.now(),
        sellerName: 'IZYHEAT Store',
        amountPaid: 450.00,
        currencyCode: 'INR',
        warrantyExpiryDate: DateTime.now(),
        amcStatus: 'none',
        serialNumber: 'SN-RAD-001',
        category: 'radiator',
      ),
    ];
  }

  @override
  Future<List<ServiceRequest>> getServiceRequests() async {
    await Future.delayed(const Duration(milliseconds: 500));
    return _requests;
  }

  @override
  Future<List<Invoice>> getInvoices() async {
    await Future.delayed(const Duration(milliseconds: 500));
    return _invoices;
  }

  @override
  Future<Technician> getTechnician(String techId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    return _mockTech;
  }

  @override
  Stream<Technician> listenToTechnicianLocation(String techId) {
    // Return a stream that updates technician location slowly towards customer location (28.5921, 77.0463)
    double customerLat = 28.5921;
    double customerLng = 77.0463;
    double startLat = 28.6045;
    double startLng = 77.0315;

    int step = 0;
    const maxSteps = 12;

    return Stream.periodic(const Duration(seconds: 8), (count) {
      step = (count % maxSteps);
      double fraction = step / (maxSteps - 1);
      double currentLat = startLat + (customerLat - startLat) * fraction;
      double currentLng = startLng + (customerLng - startLng) * fraction;

      return Technician(
        techId: _mockTech.techId,
        name: _mockTech.name,
        phone: _mockTech.phone,
        avatarUrl: _mockTech.avatarUrl,
        vehicleInfo: _mockTech.vehicleInfo,
        rating: _mockTech.rating,
        currentLocation: {'latitude': currentLat, 'longitude': currentLng},
        isOnline: true,
      );
    }).asBroadcastStream();
  }

  @override
  Future<List<SupportTicket>> getSupportTickets() async {
    await Future.delayed(const Duration(milliseconds: 500));
    return _tickets;
  }

  @override
  Future<void> createServiceRequest(ServiceRequest request) async {
    await Future.delayed(const Duration(seconds: 1));
    _requests.add(request);
  }

  @override
  Future<void> createSupportTicket(SupportTicket ticket) async {
    await Future.delayed(const Duration(seconds: 1));
    _tickets.add(ticket);
  }

  @override
  Future<void> addSupportMessage(
    String ticketId,
    String text,
    bool isUser,
  ) async {
    final ticket = _tickets.firstWhere((t) => t.ticketId == ticketId);
    ticket.messages.add({
      'sender': isUser ? 'user' : 'agent',
      'text': text,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
  }

  @override
  Future<void> payInvoice(String invoiceId) async {
    await Future.delayed(const Duration(milliseconds: 1500));
    final index = _invoices.indexWhere((inv) => inv.invoiceId == invoiceId);
    if (index != -1) {
      _invoices[index] = _invoices[index].copyWith(status: 'paid');
    }
  }

  @override
  Future<void> renewAmc(String productId) async {
    ImpersonationSession.ensureWritable();
    await Future.delayed(const Duration(milliseconds: 1500));
    final index = _mockProducts.indexWhere((prod) => prod.productId == productId);
    if (index != -1) {
      final p = _mockProducts[index];
      _mockProducts[index] = Product(
        productId: p.productId,
        productName: p.productName,
        modelNumber: p.modelNumber,
        imageUrl: p.imageUrl,
        purchasedDate: p.purchasedDate,
        sellerName: p.sellerName,
        amountPaid: p.amountPaid,
        currencyCode: p.currencyCode,
        warrantyExpiryDate: p.warrantyExpiryDate,
        amcStatus: 'active',
        amcExpiryDate: DateTime.now().add(const Duration(days: 365)),
        serialNumber: p.serialNumber,
        category: p.category,
      );
    }
  }

  @override
  Future<void> requestAmc({required String packageTitle, String? productId}) async {
    await Future.delayed(const Duration(milliseconds: 600));
  }

  @override
  Future<void> requestAmcService({required String productId, String? pipelineId}) async {
    await Future.delayed(const Duration(milliseconds: 1000));
  }

  @override
  Future<List<Map<String, dynamic>>> getActivityLogs() async {
    await Future.delayed(const Duration(milliseconds: 300));
    return [
      {
        'id': 'log_1',
        'customer_id': 'mock_user_123',
        'event_type': 'booking_created',
        'title': 'Service Visit Scheduled',
        'body': 'Your visit for Annual Boiler Tune-up is booked.',
        'created_at': DateTime.now().subtract(const Duration(hours: 4)).toIso8601String(),
      },
      {
        'id': 'log_2',
        'customer_id': 'mock_user_123',
        'event_type': 'invoice_paid',
        'title': 'Invoice Paid',
        'body': 'Your payment for invoice was processed.',
        'created_at': DateTime.now().subtract(const Duration(days: 35)).toIso8601String(),
      }
    ];
  }

  @override
  Future<String> resolveCustomerId() async {
    return '00000000-0000-0000-0000-000000000001';
  }
}

class SupabaseAuthRepository implements AuthRepository {
  final SupabaseClient _supabase = Supabase.instance.client;
  String? _pendingPhone;
  bool _isMockMode = false;
  String? _mockUid;
  final _mockAuthStateController = StreamController<String?>.broadcast();

  static String? loggedInPhone;

  SupabaseAuthRepository() {
    _initPersistentSession();
  }

  Future<void> _initPersistentSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUid = prefs.getString('customer_session_uid');
      final savedPhone = prefs.getString('customer_session_phone');
      if (savedUid != null && savedUid.isNotEmpty) {
        _mockUid = savedUid;
        _pendingPhone = savedPhone;
        loggedInPhone = savedPhone;
        _isMockMode = true;
        _mockAuthStateController.add(_mockUid);
      }
    } catch (_) {}
  }

  @override
  Stream<String?> get authStateChanges {
    final controller = StreamController<String?>();
    
    controller.add(_isMockMode ? _mockUid : _supabase.auth.currentUser?.id);

    final listener = _supabase.auth.onAuthStateChange.listen((data) {
      if (!_isMockMode) {
        controller.add(data.session?.user.id);
      }
    }, onError: (_) {
      // Gracefully ignore offline/DNS network errors on auth stream
    });

    final mockListener = _mockAuthStateController.stream.listen((uid) {
      controller.add(uid);
    });

    controller.onCancel = () {
      listener.cancel();
      mockListener.cancel();
    };

    return controller.stream;
  }

  @override
  String? get currentUid => _isMockMode ? _mockUid : _supabase.auth.currentUser?.id;

  @override
  Future<void> sendOtp(String phone, [OtpChannel channel = OtpChannel.sms]) async {
    _pendingPhone = phone;
    loggedInPhone = phone;
    try {
      await _supabase.auth.signInWithOtp(
        phone: phone,
        data: {'otp_channel': channel.name},
      );
      _isMockMode = false;
    } catch (e) {
      final errStr = e.toString();
      if (errStr.contains("phone_provider_disabled") ||
          errStr.contains("Unsupported phone provider")) {
        // Use secure backend Edge Function (send-customer-otp) for WhatsApp/SMS OTP
        _isMockMode = true;
        final res = await _supabase.functions.invoke(
          'send-customer-otp',
          body: {
            'action': 'send',
            'phone': phone,
            'channel': channel.name,
          },
        );
        final data = res.data;
        if (data is Map && data['error'] != null) {
          throw Exception(data['error'].toString());
        }
      } else {
        rethrow;
      }
    }
  }

  @override
  Future<bool> verifyOtp(String otp) async {
    if (_pendingPhone == null) {
      throw Exception('Phone number not set. Please request OTP again.');
    }
    if (_isMockMode) {
      final res = await _supabase.functions.invoke(
        'send-customer-otp',
        body: {
          'action': 'verify',
          'phone': _pendingPhone!,
          'otp': otp,
        },
      );
      final data = res.data;
      if (data is Map && data['error'] != null) {
        throw Exception(data['error'].toString());
      }
      final isValid = data is Map && data['verified'] == true;
      if (isValid) {
        _mockUid = 'cust-${_pendingPhone!.replaceAll(RegExp(r'\D'), '')}';
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('customer_session_uid', _mockUid!);
          if (_pendingPhone != null) {
            await prefs.setString('customer_session_phone', _pendingPhone!);
          }
        } catch (_) {}
        _mockAuthStateController.add(_mockUid);
        return true;
      }
      return false;
    }
    final response = await _supabase.auth.verifyOTP(
      phone: _pendingPhone!,
      token: otp,
      type: OtpType.sms,
    );
    if (response.user != null) {
      SupabaseAuthRepository.loggedInPhone = _pendingPhone!;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('customer_session_phone', _pendingPhone!);
        await prefs.setString('customer_session_uid', response.user!.id);
      } catch (_) {}
    }
    return response.user != null;
  }

  @override
  Future<void> logout() async {
    // Never sign out the admin's real Supabase session while previewing a customer.
    if (ImpersonationSession.isActive) {
      ImpersonationSession.current = null;
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('customer_session_uid');
      await prefs.remove('customer_session_phone');
    } catch (_) {}
    if (_isMockMode) {
      _mockUid = null;
      _pendingPhone = null;
      loggedInPhone = null;
      _mockAuthStateController.add(null);
    } else {
      await _supabase.auth.signOut();
    }
  }

  @override
  Future<Map<String, dynamic>> getUserProfile() async {
    final imp = ImpersonationSession.current;
    if (imp != null) {
      try {
        final customer = await _supabase
            .from('customers')
            .select()
            .eq('id', imp.customerId)
            .maybeSingle();
        if (customer != null) {
          final name = (customer['customer_name'] ??
                  customer['contact_person'] ??
                  imp.name)
              .toString();
          return {
            'name': name,
            'phone': customer['phone'] ?? imp.phone,
            'email': customer['email'] ?? imp.email,
            'avatarUrl':
                'https://api.dicebear.com/7.x/adventurer/svg?seed=${name.replaceAll(' ', '')}',
            'savedAddresses': [customer['address'] ?? '']
                .where((addr) => (addr as String).isNotEmpty)
                .toList(),
            'preferenceSettings': {'push': true, 'sms': true, 'email': false},
          };
        }
      } catch (_) {}
      return {
        'name': imp.name,
        'phone': imp.phone,
        'email': imp.email,
        'avatarUrl':
            'https://api.dicebear.com/7.x/adventurer/svg?seed=${imp.name.replaceAll(' ', '')}',
        'savedAddresses': <String>[],
        'preferenceSettings': {'push': true, 'sms': true, 'email': false},
      };
    }

    final uid = currentUid;
    if (uid == null) return {};

    String cleanPhone = _pendingPhone ?? _supabase.auth.currentUser?.phone ?? '';
    if (cleanPhone.isEmpty && uid.startsWith('mock-user-')) {
      cleanPhone = uid.replaceAll('mock-user-', '');
    }
    final cleanDigits = cleanPhone.replaceAll(RegExp(r'\D'), '');
    final last10 = cleanDigits.length >= 10 ? cleanDigits.substring(cleanDigits.length - 10) : cleanDigits;

    if (cleanDigits.isNotEmpty) {
      try {
        final customerResult = await _supabase
            .from('customers')
            .select()
            .or('phone.eq.$cleanPhone,phone.eq.$cleanDigits,phone.ilike.%$last10')
            .isFilter('parent_customer_id', null)
            .limit(1);

        if (customerResult.isNotEmpty) {
          final customer = customerResult.first;
          final name = customer['customer_name'] ?? customer['contact_person'] ?? 'Customer';
          return {
            'name': name,
            'phone': customer['phone'] ?? cleanPhone,
            'email': customer['email'] ?? '',
            'avatarUrl': 'https://api.dicebear.com/7.x/adventurer/svg?seed=${name.replaceAll(' ', '')}',
            'savedAddresses': [customer['address'] ?? ''].where((addr) => (addr as String).isNotEmpty).toList(),
            'preferenceSettings': {'push': true, 'sms': true, 'email': false},
          };
        }
      } catch (_) {}
    }

    if (_isMockMode || uid.startsWith('mock-user-')) {
      try {
        final response = await _supabase
            .from('customer_profiles')
            .select();
        
        for (final row in response as List) {
          final rowPhone = (row['phone'] as String?)?.replaceAll(RegExp(r'\D'), '') ?? '';
          if (rowPhone.isNotEmpty && (rowPhone == cleanDigits || cleanDigits.endsWith(rowPhone) || rowPhone.endsWith(cleanDigits))) {
            return {
              'name': row['full_name'] ?? 'Customer',
              'phone': row['phone'] ?? cleanPhone,
              'email': row['email'] ?? '',
              'avatarUrl': 'https://api.dicebear.com/7.x/adventurer/svg?seed=${(row['full_name'] ?? 'Jane').replaceAll(' ', '')}',
              'savedAddresses': [],
              'preferenceSettings': {'push': true, 'sms': true, 'email': false},
            };
          }
        }
      } catch (_) {}

      return {
        'name': 'Customer',
        'phone': cleanPhone,
        'email': '',
        'avatarUrl': 'https://api.dicebear.com/7.x/adventurer/svg?seed=Customer',
        'savedAddresses': [],
        'preferenceSettings': {'push': true, 'sms': true, 'email': false},
      };
    }

    var response = await _supabase
        .from('customer_profiles')
        .select()
        .eq('id', uid)
        .maybeSingle();

    response ??= await _supabase
          .from('profiles')
          .select()
          .eq('id', uid)
          .maybeSingle();

    final fullName = response?['full_name'] ?? 'Customer';
    final pPhone = response?['phone'] ?? _pendingPhone ?? '';
    final pEmail = response?['email'] ?? '';

    return {
      'name': fullName,
      'phone': pPhone,
      'email': pEmail,
      'avatarUrl':
          'https://api.dicebear.com/7.x/adventurer/svg?seed=${fullName.replaceAll(' ', '')}',
      'savedAddresses': [],
      'preferenceSettings': {'push': true, 'sms': true, 'email': false},
    };
  }

  @override
  Future<void> updateProfile({
    required String name,
    required String email,
    required List<String> addresses,
  }) async {
    ImpersonationSession.ensureWritable();
    final imp = ImpersonationSession.current;
    if (imp != null) {
      await _supabase
          .from('customers')
          .update({'customer_name': name, 'email': email})
          .eq('id', imp.customerId);
      return;
    }

    final uid = currentUid;
    if (uid == null) return;

    if (_isMockMode || uid.startsWith('mock-user-')) {
      return;
    }

    try {
      await _supabase
          .from('customer_profiles')
          .update({'full_name': name, 'email': email})
          .eq('id', uid);
    } catch (_) {
      try {
        await _supabase
            .from('profiles')
            .update({'full_name': name, 'email': email})
            .eq('id', uid);
      } catch (_) {}
    }
  }
}

class SupabaseCustomerRepository implements CustomerRepository {
  final SupabaseClient _supabase;
  SupabaseCustomerRepository({SupabaseClient? client})
      : _supabase = client ?? Supabase.instance.client;

  static String? _cacheOwner;
  static List<Product>? _cachedProducts;
  static List<Product>? cachedProductsFor(String? uid) =>
      uid != null && uid == _cacheOwner ? _cachedProducts : null;

  // Viewing products, bookings or invoices must never register a new customer.
  Future<String> _resolveCustomerId({bool createIfMissing = false}) async {
    final imp = ImpersonationSession.current;
    if (imp != null && imp.customerId.isNotEmpty) {
      return imp.customerId;
    }

    // 1. Check customer portal session phone first
    String? phone = SupabaseAuthRepository.loggedInPhone;
    String? email;

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPhone = prefs.getString('customer_session_phone');
      final savedUid = prefs.getString('customer_session_uid');
      if (savedPhone != null && savedPhone.isNotEmpty) {
        phone = savedPhone;
        SupabaseAuthRepository.loggedInPhone = savedPhone;
      } else if (savedUid != null && savedUid.startsWith('mock-user-')) {
        phone = savedUid.replaceAll('mock-user-', '');
        SupabaseAuthRepository.loggedInPhone = phone;
      }
    } catch (_) {}

    final currentUser = _supabase.auth.currentUser;
    if (phone == null || phone.isEmpty) {
      phone = currentUser?.phone ?? currentUser?.userMetadata?['phone']?.toString();
      email = currentUser?.email;
    }

    String fullName = 'Customer (${phone ?? email})';
    if ((phone == null || phone.isEmpty) && currentUser != null) {
      final profile = await _supabase.from('customer_profiles')
          .select('full_name, email, phone').eq('id', currentUser.id).maybeSingle()
          ?? await _supabase.from('profiles')
              .select('full_name, email, phone').eq('id', currentUser.id).maybeSingle();
      fullName = profile?['full_name'] ?? fullName;
      phone = profile?['phone'] ?? phone;
      email = profile?['email'] ?? email;
    }

    final match = await findExistingCustomer(
      _supabase,
      phone: phone ?? '',
      email: email ?? '',
    );
    if (match != null) return match['id'] as String;
    if (!createIfMissing) return '';
    if (customerPhoneKey(phone).isEmpty && (email ?? '').trim().isEmpty) {
      throw StateError('A registered customer contact is required.');
    }

    final cleanEmail = (email ?? '').trim().toLowerCase();
    final cleanName = fullName.trim().toLowerCase();

    // STRICT GUARD: Staff / Admin accounts must NEVER be auto-created as customers!
    if (cleanEmail.endsWith('@insiya.com') ||
        cleanEmail.endsWith('@izyheat.com') ||
        cleanName.contains('admin') ||
        cleanEmail.contains('admin@')) {
      throw Exception('Access denied: Staff accounts cannot be registered as customers.');
    }

    final insertData = {
      'customer_name': fullName,
      'contact_person': fullName,
      'phone': phone ?? '',
      'email': email ?? '',
    };

    if (currentUser?.id != null && !currentUser!.id.startsWith('mock-user-')) {
      insertData['created_by'] = currentUser.id;
    }

    final newCustomer = await _supabase
        .from('customers')
        .insert(insertData)
        .select('id')
        .single();
    return newCustomer['id'] as String;
  }

  @override
  Future<String> resolveCustomerId() async {
    return _resolveCustomerId(createIfMissing: true);
  }

  @override
  Future<List<Product>> getProducts() async {
    final imp = ImpersonationSession.current;
    final prefs = await SharedPreferences.getInstance();
    final owner = imp?.customerId ??
        prefs.getString('customer_session_uid') ??
        _supabase.auth.currentUser?.id;
    if (owner == null || owner.isEmpty) return [];
    final cacheKey = 'customer_cached_products_json_$owner';
    var cached = imp != null ? null : cachedProductsFor(owner);
    if (cached == null && imp == null) {
      try {
        final raw = prefs.getString(cacheKey);
        if (raw != null) {
          cached = (jsonDecode(raw) as List)
              .map((e) => Product.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        }
      } catch (_) {}
    }

    try {
      String? sessionPhone = imp?.phone ?? SupabaseAuthRepository.loggedInPhone;
      if (imp == null) {
        try {
          final prefs = await SharedPreferences.getInstance();
          sessionPhone = prefs.getString('customer_session_phone') ?? sessionPhone;
          final sessionUid = prefs.getString('customer_session_uid');
          if ((sessionPhone == null || sessionPhone.isEmpty) && sessionUid != null && sessionUid.startsWith('mock-user-')) {
            sessionPhone = sessionUid.replaceAll('mock-user-', '');
          }
        } catch (_) {}

        if (sessionPhone == null || sessionPhone.isEmpty) {
          final currentAuthUser = _supabase.auth.currentUser;
          sessionPhone = currentAuthUser?.phone ?? currentAuthUser?.userMetadata?['phone']?.toString();
          if (sessionPhone != null && sessionPhone.isNotEmpty) {
            SupabaseAuthRepository.loggedInPhone = sessionPhone;
          }
        }
      }

      String cleanDigits = (sessionPhone ?? '').replaceAll(RegExp(r'\D'), '');

      String? userEmail = imp != null
          ? imp.email.trim().toLowerCase()
          : _supabase.auth.currentUser?.email?.trim().toLowerCase();

      if (imp == null) {
        try {
          final currentUid = _supabase.auth.currentUser?.id;
          if (currentUid != null && !currentUid.startsWith('mock-user-')) {
            var profile = await _supabase
                .from('customer_profiles')
                .select('full_name, email, phone')
                .eq('id', currentUid)
                .maybeSingle();
            profile ??= await _supabase
                  .from('profiles')
                  .select('full_name, email, phone')
                  .eq('id', currentUid)
                  .maybeSingle();
            if (profile != null) {
              userEmail = (profile['email'] as String?)?.trim().toLowerCase() ?? userEmail;

              final pPhone = (profile['phone'] as String?)?.replaceAll(RegExp(r'\D'), '');
              if (cleanDigits.isEmpty && pPhone != null && pPhone.isNotEmpty) {
                cleanDigits = pPhone;
              }
            }
          }
        } catch (_) {}
      }

      final allCustomerIds = <String>{};
      if (imp != null && imp.customerId.isNotEmpty) {
        allCustomerIds.add(imp.customerId);
      }
      // Include related firm profiles, but never infer ownership from a name
      // or from the part of an email before the @ symbol.
      final key = customerPhoneKey(cleanDigits);
      if (key.isNotEmpty) {
        final matches = await _supabase.from('customers').select('id, phone')
            .isFilter('deleted_at', null)
            .ilike('phone', '%${key.split('').join('%')}%');
        for (final row in matches) {
          if (customerPhoneKey(row['phone']) == key) {
            allCustomerIds.add(row['id'] as String);
          }
        }
      }

      // Also get the resolved customer ID
      try {
        final resolvedId = await _resolveCustomerId();
        if (resolvedId.isNotEmpty) allCustomerIds.add(resolvedId);
      } catch (_) {}

      dynamic response;
      if (allCustomerIds.isNotEmpty) {
        try {
          response = await _supabase
              .from('sales_pipelines')
              .select('''
                id,
                created_at,
                customer_id,
                status,
                current_step,
                product_id,
                products (id, name, category, image_urls, brochure_urls),
                customers (id, address, company_name, customer_name),
                sales_orders (shipping_address, line_items, grand_total, status),
                quotations (grand_total, line_items, quotation_number, status),
                warranty_cards (start_date, end_date)
              ''')
              .inFilter('customer_id', allCustomerIds.toList())
              .or('status.eq.completed,current_step.eq.completed');
        } catch (e) {
          print("Primary pipelines query fallback: $e");
          try {
            response = await _supabase
                .from('sales_pipelines')
                .select('*, products(*), customers(*), sales_orders(*), quotations(*), warranty_cards(*)')
                .inFilter('customer_id', allCustomerIds.toList())
                .or('status.eq.completed,current_step.eq.completed');
          } catch (_) {
            response = [];
          }
        }
      }

      // Fallback matching by customer phone across all pipelines if list is empty
      if ((response as List? ?? []).isEmpty) {
        try {
          final allPipes = await _supabase
              .from('sales_pipelines')
              .select('id, created_at, customer_id, status, current_step, product_id, products(*), customers(*), sales_orders(*), quotations(*), warranty_cards(*)')
              .or('status.eq.completed,current_step.eq.completed');
          final matchingPipes = <Map<String, dynamic>>[];
          for (final p in (allPipes as List? ?? [])) {
            final cust = p['customers'] as Map<String, dynamic>?;
            final cPhone = (cust?['phone'] as String?)?.replaceAll(RegExp(r'\D'), '') ?? '';
            final cEmail = (cust?['email'] as String?)?.trim().toLowerCase() ?? '';
            final pipeMatch = (key.isNotEmpty && customerPhoneKey(cPhone) == key) ||
                (key.isEmpty && userEmail != null && userEmail.isNotEmpty && cEmail == userEmail);
            if (pipeMatch) {
              matchingPipes.add(p as Map<String, dynamic>);
            }
          }
          if (matchingPipes.isNotEmpty) {
            response = matchingPipes;
          }
        } catch (_) {}
      }

      // Fetch service requests count for this customer
      int requestedCount = 0;
      try {
        if (allCustomerIds.isNotEmpty) {
          final reqRes = await _supabase
              .from('service_requests')
              .select('id')
              .inFilter('customer_id', allCustomerIds.toList());
          requestedCount = (reqRes as List).length;
        }
      } catch (_) {}

      // Pre-fetch catalog products to resolve images & specs by base product name
      List<Map<String, dynamic>> catalogProducts = [];
      try {
        final cpRes = await _supabase.from('products').select('id, name, category, image_urls, brochure_urls, base_specs');
        catalogProducts = List<Map<String, dynamic>>.from(cpRes as List? ?? []);
      } catch (_) {}

      Map<String, dynamic>? findCatalogProduct(String name) {
        if (name.trim().isEmpty) return null;
        final trimmed = name.trim().toLowerCase();
        for (final cp in catalogProducts) {
          final cpName = (cp['name']?.toString() ?? '').trim().toLowerCase();
          if (cpName.isNotEmpty && cpName == trimmed) return cp;
        }
        // Extract base product name: strip " - ", " + ", " ("
        String base = trimmed;
        if (base.contains(' - ')) {
          base = base.split(' - ').first.trim();
        } else if (base.contains(' + ')) {
          base = base.split(' + ').first.trim();
        } else if (base.contains(' (')) {
          base = base.split(' (').first.trim();
        }
        for (final cp in catalogProducts) {
          final cpName = (cp['name']?.toString() ?? '').trim().toLowerCase();
          if (cpName.isNotEmpty && (cpName == base || base.contains(cpName) || cpName.contains(base))) {
            return cp;
          }
        }
        for (final cp in catalogProducts) {
          final cpName = (cp['name']?.toString() ?? '').trim().toLowerCase();
          if (cpName.isNotEmpty && (trimmed.contains(cpName) || cpName.contains(trimmed))) {
            return cp;
          }
        }
        // Check linked_items (items treated as products)
        for (final cp in catalogProducts) {
          final specs = cp['base_specs'] as Map<String, dynamic>? ?? {};
          final linkedList = (specs['linked_items'] as List?)
                  ?.map((e) => e.toString().toLowerCase())
                  .toList() ??
              [];
          for (final item in linkedList) {
            if (trimmed == item || trimmed.contains(item) || item.contains(trimmed)) {
              return cp;
            }
          }
        }
        return null;
      }

      final purchases = (response as List? ?? []).whereType<Map<String, dynamic>>().toList();
      final owners = purchases.map((item) => item['customer_id']).whereType<String>().toSet();
      var coverage = <String, AmcCoverage>{};
      if (owners.isNotEmpty) {
        try {
          final contracts = await _supabase
              .from('amc_contracts')
              .select('id, status, start_date, end_date, amc_number, number_of_visits_included, pipeline_id, product_id, customer_id, amc_service_visits (id, visit_number, scheduled_date, completed_date, status)')
              .inFilter('customer_id', owners.toList());
          coverage = AmcCoverage.byPipeline(purchases, contracts, now: DateTime.now());
        } catch (_) {
          debugPrint('AMC coverage could not be refreshed.');
        }
      }

      final list = <Product>[];
      for (final item in purchases) {
        final pipelineId = item['id'] as String;
        final createdAtStr = item['created_at'] as String;
        final purchasedDate = DateTime.tryParse(createdAtStr) ?? DateTime.now();

        final productData = item['products'] is Map
            ? Map<String, dynamic>.from(item['products'] as Map)
            : <String, dynamic>{};

        // Quote & Sales Order data
        Map<String, dynamic>? quoteData;
        if (item['quotations'] is List && (item['quotations'] as List).isNotEmpty) {
          final qList = (item['quotations'] as List).whereType<Map>().toList();
          final withItems = qList.firstWhere(
            (q) => q['line_items'] != null && (q['line_items'] as List? ?? []).isNotEmpty,
            orElse: () => qList.first,
          );
          quoteData = Map<String, dynamic>.from(withItems);
        } else if (item['quotations'] is Map) {
          quoteData = Map<String, dynamic>.from(item['quotations'] as Map);
        }

        Map<String, dynamic>? soData;
        if (item['sales_orders'] is List && (item['sales_orders'] as List).isNotEmpty) {
          final sList = (item['sales_orders'] as List).whereType<Map>().toList();
          final withItems = sList.firstWhere(
            (s) => s['line_items'] != null && (s['line_items'] as List? ?? []).isNotEmpty,
            orElse: () => sList.first,
          );
          soData = Map<String, dynamic>.from(withItems);
        } else if (item['sales_orders'] is Map) {
          soData = Map<String, dynamic>.from(item['sales_orders'] as Map);
        }

        // Direct query fallback for quotation if not yet loaded with line_items
        if (quoteData == null || quoteData['line_items'] == null) {
          try {
            final qRes = await _supabase
                .from('quotations')
                .select('grand_total, line_items, quotation_number, status')
                .eq('pipeline_id', pipelineId)
                .order('created_at', ascending: false)
                .limit(1)
                .maybeSingle();
            if (qRes != null) {
              quoteData = Map<String, dynamic>.from(qRes);
            }
          } catch (_) {}
        }

        String? lineItemDesc;
        void findFirstItemDesc(dynamic rawItems) {
          if (lineItemDesc != null && lineItemDesc!.isNotEmpty) return;
          if (rawItems == null) return;
          List list = [];
          if (rawItems is List) {
            list = rawItems;
          } else if (rawItems is String && rawItems.trim().isNotEmpty) {
            try {
              list = jsonDecode(rawItems) as List;
            } catch (_) {}
          }
          for (final it in list) {
            if (it is Map) {
              final desc = (it['description'] ?? it['item_name'] ?? it['name'] ?? '').toString().trim();
              if (desc.isNotEmpty) {
                lineItemDesc = desc;
                break;
              }
            } else if (it is String && it.trim().isNotEmpty) {
              lineItemDesc = it.trim();
              break;
            }
          }
        }

        findFirstItemDesc(quoteData?['line_items']);
        findFirstItemDesc(soData?['line_items']);

        final productName = productData['name'] as String? 
            ?? lineItemDesc 
            ?? item['product_name'] as String?
            ?? item['deal_name'] as String?
            ?? 'IZYHEAT System';

        final matchedCatalog = findCatalogProduct(productName);
        final String resolvedProductType = (matchedCatalog?['name'] as String?)
            ?? (productData['name'] as String?)
            ?? (matchedCatalog?['category'] as String?)
            ?? (productData['category'] as String?)
            ?? productName;
        final String category = resolvedProductType;
        final modelNumber = (lineItemDesc != null && lineItemDesc!.isNotEmpty)
            ? lineItemDesc!
            : ((productData['model_number'] as String?) 
                ?? (matchedCatalog?['category'] as String?)?.toUpperCase()
                ?? (productData['category'] as String?)?.toUpperCase() 
                ?? 'COMMERCIAL');
        
        var imgList = List<String>.from(productData['image_urls'] ?? []);
        if (imgList.isEmpty && matchedCatalog != null) {
          imgList = List<String>.from(matchedCatalog['image_urls'] ?? []);
        }
        final String firstImg = imgList.isNotEmpty ? imgList.first : '';

        // Seller/Dealer
        final sellerName = 'IZYHEAT Industry';

        // Price paid
        final amountPaid = (quoteData?['grand_total'] as num?)?.toDouble() 
            ?? (soData?['grand_total'] as num?)?.toDouble() 
            ?? 0.0;

        // Warranty
        Map<String, dynamic>? warrantyData;
        if (item['warranty_cards'] is List && (item['warranty_cards'] as List).isNotEmpty) {
          final firstW = (item['warranty_cards'] as List).first;
          if (firstW is Map) warrantyData = Map<String, dynamic>.from(firstW);
        }
        final warrantyStartDateStr = warrantyData?['start_date'] as String?;
        final warrantyEndDateStr = warrantyData?['end_date'] as String?;
        
        final warrantyStartDate = warrantyStartDateStr != null 
            ? DateTime.tryParse(warrantyStartDateStr) ?? purchasedDate
            : purchasedDate;
            
        final warrantyExpiryDate = warrantyEndDateStr != null 
            ? DateTime.tryParse(warrantyEndDateStr) ?? purchasedDate.add(const Duration(days: 365))
            : purchasedDate.add(const Duration(days: 365));

        // Installation Location
        final custData = item['customers'] is Map ? Map<String, dynamic>.from(item['customers'] as Map) : null;
        final installationAddress = custData?['address'] as String? ?? soData?['shipping_address'] as String?;

        // Only server-confirmed coverage can activate service benefits.
        final plan = coverage[pipelineId];
        final contract = plan?.contract;
        final amcStatus = plan?.status ?? 'none';
        final amcExpiryDate = plan?.expiry;
        final serialNumber = contract?['amc_number'] as String? ?? pipelineId;
        final visitsIncluded = contract?['number_of_visits_included'] as int? ?? 0;
        final amcVisits = (contract?['amc_service_visits'] as List? ?? [])
            .whereType<Map<String, dynamic>>().toList();
        final visitsCompleted = amcVisits.where((v) => v['status'] == 'completed').length;

        // Extract line items / components purchased with this product
        final List<String> extractedItems = [];
        void extractFromRawItems(dynamic rawItems) {
          if (rawItems == null) return;
          List itemsList = [];
          if (rawItems is List) {
            itemsList = rawItems;
          } else if (rawItems is String) {
            try {
              itemsList = jsonDecode(rawItems);
            } catch (_) {}
          }
          for (final it in itemsList) {
            if (it is Map) {
              final n = (it['name'] ?? it['item_name'] ?? it['description'] ?? '').toString().trim();
              final q = it['qty'] ?? it['quantity'];
              if (n.isNotEmpty) {
                String qStr = '';
                if (q != null) {
                  final numVal = num.tryParse(q.toString());
                  if (numVal != null) {
                    qStr = numVal % 1 == 0 ? numVal.toInt().toString() : numVal.toString();
                  } else {
                    qStr = q.toString().trim();
                  }
                }
                final str = (qStr.isNotEmpty && qStr != '0') ? '$n (Qty: $qStr)' : n;
                if (!extractedItems.contains(str)) extractedItems.add(str);
              }
            } else if (it is String && it.trim().isNotEmpty) {
              final str = it.trim();
              if (!extractedItems.contains(str)) extractedItems.add(str);
            }
          }
        }

        extractFromRawItems(quoteData?['line_items']);
        extractFromRawItems(soData?['line_items']);

        if (extractedItems.isEmpty && lineItemDesc != null && lineItemDesc!.isNotEmpty) {
          extractedItems.add(lineItemDesc!);
        }

        // Strict verification: only genuinely purchased/completed systems are displayed
        final pStatus = (item['status'] as String? ?? '').toLowerCase();
        final pStep = (item['current_step'] as String? ?? '').toLowerCase();
        final isCompleted = pStatus == 'completed' || pStep == 'completed';
        final hasConfirmedOrder = soData != null && (soData['status'] == 'confirmed' || soData['status'] == 'completed' || soData['status'] == 'dispatched');
        final hasWarranty = warrantyData != null;
        final hasAmc = amcStatus == 'active';

        if (!isCompleted && !hasConfirmedOrder && !hasWarranty && !hasAmc) {
          continue; // Skip deals/inquiries in progress that have not been purchased
        }

        list.add(Product(
          productId: pipelineId,
          productName: productName,
          modelNumber: modelNumber,
          imageUrl: firstImg.isNotEmpty ? firstImg : _getDefaultProductImage(category),
          imageUrls: imgList.isNotEmpty ? imgList : [firstImg.isNotEmpty ? firstImg : _getDefaultProductImage(category)],
          purchasedDate: purchasedDate,
          sellerName: sellerName,
          amountPaid: amountPaid,
          currencyCode: 'INR',
          warrantyStartDate: warrantyStartDate,
          warrantyExpiryDate: warrantyExpiryDate,
          amcStatus: amcStatus,
          amcContractId: contract?['id'] as String?,
          amcExpiryDate: amcExpiryDate,
          serialNumber: serialNumber,
          category: category,
          numberOfVisitsIncluded: visitsIncluded,
          numberOfVisitsCompleted: visitsCompleted,
          brochureUrls: (productData['brochure_urls'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [],
          installationAddress: installationAddress,
          amcVisits: amcVisits,
          requestedServicesCount: requestedCount,
          includedItems: extractedItems,
        ));
      }

      // Old customer products use the same verified customer IDs as purchases.
      try {
        final targetCustomerIds = allCustomerIds;
        if (targetCustomerIds.isNotEmpty) {
          final oldCusts = await _supabase
              .from('customers')
              .select('id, customer_name, company_name, phone, address, created_at, notes')
              .inFilter('id', targetCustomerIds.toList());

          for (final oc in (oldCusts as List? ?? [])) {
            final oNotes = oc['notes'] as String? ?? '';
            if (oNotes.contains('[OLD_CUSTOMER_DATA:')) {
              final sIdx = oNotes.indexOf('[OLD_CUSTOMER_DATA:') + '[OLD_CUSTOMER_DATA:'.length;
              final eIdx = oNotes.lastIndexOf(']');
              if (eIdx > sIdx) {
                final jsonStr = oNotes.substring(sIdx, eIdx).trim();
                final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
                final prods = decoded['products'] as List? ?? [];
                final custId = oc['id'] as String;
                final custAddr = oc['address'] as String?;
                final createdAtStr = oc['created_at'] as String?;
                final regDate = createdAtStr != null ? (DateTime.tryParse(createdAtStr) ?? DateTime.now()) : DateTime.now();

                int pIdx = 0;
                for (final p in prods) {
                  final pName = (p['name'] as String? ?? '').trim();
                  if (pName.isNotEmpty) {
                    final alreadyInList = list.any((existing) => 
                      existing.productName.toLowerCase() == pName.toLowerCase() ||
                      existing.productId == 'old_cust_${custId}_$pIdx'
                    );
                    if (!alreadyInList) {
                      final matchedCat = findCatalogProduct(pName);
                      var imgList = List<String>.from(matchedCat?['image_urls'] ?? []);
                      final firstImg = imgList.isNotEmpty ? imgList.first : '';
                      final cat = (matchedCat?['category'] as String?) ?? 'COMMERCIAL';

                      // Extract actual purchase date entered for this product / old customer
                      DateTime productPurchaseDate = regDate;
                      if (p['purchase_date'] != null) {
                        final parsed = DateTime.tryParse(p['purchase_date'].toString());
                        if (parsed != null) productPurchaseDate = parsed;
                      } else if (decoded['customer_since'] != null) {
                        final parsed = DateTime.tryParse(decoded['customer_since'].toString());
                        if (parsed != null) productPurchaseDate = parsed;
                      }

                      // Extract purchased items / components for this old customer product
                      final List<String> oldCustItems = [];
                      final rawItems = p['items'] as List? ?? [];
                      for (final it in rawItems) {
                        if (it is Map) {
                          final n = (it['name'] ?? it['item_name'] ?? it['description'] ?? '').toString().trim();
                          final q = it['qty'] ?? it['quantity'];
                          if (n.isNotEmpty) {
                            final str = (q != null && q.toString().isNotEmpty) ? '$n (Qty: $q)' : n;
                            if (!oldCustItems.contains(str)) oldCustItems.add(str);
                          }
                        } else if (it is String && it.trim().isNotEmpty) {
                          final str = it.trim();
                          if (!oldCustItems.contains(str)) oldCustItems.add(str);
                        }
                      }

                      list.add(
                        Product(
                          productId: 'old_cust_${custId}_$pIdx',
                          productName: pName,
                          modelNumber: pName.toUpperCase(),
                          imageUrl: firstImg,
                          imageUrls: imgList,
                          purchasedDate: productPurchaseDate,
                          sellerName: 'IZYHEAT Industry',
                          amountPaid: 0.0,
                          currencyCode: 'INR',
                          warrantyStartDate: productPurchaseDate,
                          warrantyExpiryDate: productPurchaseDate.add(const Duration(days: 365)),
                          amcStatus: 'none',
                          serialNumber: 'OLD-CUST-${custId.length >= 6 ? custId.substring(0, 6).toUpperCase() : custId}',
                          category: cat,
                          installationAddress: custAddr,
                          requestedServicesCount: requestedCount,
                          includedItems: oldCustItems,
                        ),
                      );
                    }
                    pIdx++;
                  }
                }
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Error loading old customer products in getProducts: $e');
      }

      if (imp == null) {
        _cacheOwner = owner;
        _cachedProducts = list;
        try {
          await prefs.setString(cacheKey, jsonEncode(list.map((p) => p.toJson()).toList()));
        } catch (_) {}
      }

      return list;
    } catch (e) {
      print("Error fetching purchased products: $e");
      return cached ?? [];
    }
  }

  @override
  Future<void> requestAmc({required String packageTitle, String? productId}) async {
    ImpersonationSession.ensureWritable();
    try {
      final customerId = await _resolveCustomerId(createIfMissing: true);

      final customerData = await _supabase
          .from('customers')
          .select('company_name, contact_person, phone, created_by')
          .eq('id', customerId)
          .maybeSingle();

      final custName = customerData?['company_name'] ?? customerData?['contact_person'] ?? 'Customer';
      final custPhone = customerData?['phone'] ?? '';
      final createdBy = customerData?['created_by'] as String?;

      // Notify staff (admin, sales_head, service_head, manager, and customer creator)
      final userIdsToNotify = <String>{};
      if (createdBy != null && createdBy.isNotEmpty) {
        userIdsToNotify.add(createdBy);
      }
      try {
        final staffResponse = await _supabase
            .from('profiles')
            .select('id, roles, role');
        for (final staff in (staffResponse as List? ?? [])) {
          final sid = staff['id'] as String?;
          final role = (staff['role'] as String? ?? '').toLowerCase();
          final rolesList = (staff['roles'] is List) ? (staff['roles'] as List).map((e) => e.toString().toLowerCase()).toList() : [];
          if (role == 'admin' || role == 'manager' || role == 'sales_head' || role == 'service_head' ||
              rolesList.contains('admin') || rolesList.contains('manager') || rolesList.contains('sales_head') || rolesList.contains('service_head')) {
            if (sid != null) userIdsToNotify.add(sid);
          }
        }
      } catch (e) {
        print("Error querying staff for notification: $e");
      }

      if (userIdsToNotify.isEmpty) {
        throw StateError('No AMC contact available.');
      }
      await _supabase.from('notifications').insert([
        for (final uid in userIdsToNotify)
          {
            'user_id': uid,
            'title': 'New AMC Package Request 🛡️',
            'body': 'Customer $custName ($custPhone) has requested $packageTitle.',
            'type': 'amc_package_request',
            'is_read': false,
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
      ]);

      final currentUser = _supabase.auth.currentUser;
      if (currentUser != null) {
        try {
          await _supabase.from('activity_log').insert({
            'customer_id': currentUser.id,
            'event_type': 'amc_requested',
            'title': 'AMC Requested: $packageTitle',
            'body': 'You requested $packageTitle. Our team will contact you shortly.',
            'created_at': DateTime.now().toUtc().toIso8601String(),
          });
        } catch (_) {}
      }
    } catch (e) {
      print("Error in requestAmc: $e");
      rethrow;
    }
  }

  @override
  Future<List<Product>> getAdvertisementProducts() async {
    try {
      final customerId = await _resolveCustomerId();
      final pipelinesResponse = customerId.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _supabase.from('sales_pipelines').select('product_id')
              .eq('customer_id', customerId);
      
      final purchasedProductIds = (pipelinesResponse as List)
          .map((item) => item['product_id'] as String)
          .toSet();

      final dbProducts = await _supabase
          .from('products')
          .select()
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('name');

      final advertisementProducts = <Product>[];
      for (final p in dbProducts as List) {
        final String prodId = p['id'] as String;
        if (purchasedProductIds.contains(prodId)) continue;

        final imgList = List<String>.from(p['image_urls'] ?? []);
        final String firstImg = imgList.isNotEmpty ? imgList.first : '';
        final baseSpecs = p['base_specs'] as Map<String, dynamic>?;
        final caps = (baseSpecs?['capacities'] as List?)?.map((e) => e.toString()).toList() ?? [];

        advertisementProducts.add(Product(
          productId: prodId,
          productName: p['name'] as String? ?? 'IZYHEAT System',
          modelNumber: p['model_number'] as String? ?? p['category'] as String? ?? 'IZY-01',
          imageUrl: firstImg,
          imageUrls: imgList,
          purchasedDate: DateTime.now().add(const Duration(days: 3650)), // Far future to mark as NOT purchased
          sellerName: 'IZYHEAT Store',
          amountPaid: (p['base_price'] as num?)?.toDouble() ?? 0.0,
          currencyCode: 'INR',
          warrantyExpiryDate: DateTime.now(),
          amcStatus: 'none',
          serialNumber: p['hsn_code'] ?? p['id'],
          category: p['category'] as String? ?? 'other',
          brochureUrls: (p['brochure_urls'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [],
          capacities: caps,
        ));
      }
      return advertisementProducts;
    } catch (e) {
      print("Error fetching advertisement products: $e");
      return [];
    }
  }

  @override
  Future<List<ServiceRequest>> getServiceRequests() async {
    final list = <ServiceRequest>[];
    final seenIds = <String>{};

    try {
      final imp = ImpersonationSession.current;
      final customerId = await _resolveCustomerId();
      final prefs = await SharedPreferences.getInstance();
      final savedPhone = imp?.phone ??
          prefs.getString('customer_session_phone') ??
          _supabase.auth.currentUser?.phone ??
          '';
      final cleanCustPhone = savedPhone.replaceAll(RegExp(r'\D'), '');
      final last10CustPhone = cleanCustPhone.length >= 10 ? cleanCustPhone.substring(cleanCustPhone.length - 10) : cleanCustPhone;

      // Fetch technician phone numbers map
      final techPhoneMap = <String, String>{};
      final techNamePhoneMap = <String, String>{};
      try {
        final techRows = await _supabase.from('technicians').select('id, name, phone');
        for (final t in (techRows as List? ?? [])) {
          final tid = t['id'] as String?;
          final tname = (t['name'] as String?)?.trim().toLowerCase();
          final tphone = t['phone'] as String?;
          if (tid != null && tphone != null && tphone.isNotEmpty) {
            techPhoneMap[tid] = tphone;
          }
          if (tname != null && tphone != null && tphone.isNotEmpty) {
            techNamePhoneMap[tname] = tphone;
          }
        }
      } catch (_) {}

      // 1. Fetch complaints from public.complaints
      try {
        final complaintsRes = await _supabase
            .from('complaints')
            .select()
            .order('created_at', ascending: false);

        for (final item in complaintsRes as List) {
          final id = item['id'] as String;
          if (seenIds.contains(id)) continue;

          final itemCustId = item['customer_id']?.toString() ?? '';
          final itemCustPhone = (item['customer_phone']?.toString() ?? '').replaceAll(RegExp(r'\D'), '');

          // Check if matches resolved customerId OR customer phone
          final matchesId = itemCustId.isNotEmpty && itemCustId == customerId;
          final matchesPhone = last10CustPhone.isNotEmpty &&
              customerPhoneKey(itemCustPhone) == last10CustPhone;

          if (!matchesId && !matchesPhone) continue;

          seenIds.add(id);

          final ticketNumber = item['ticket_number'] as String? ?? '#CMP';
          final title = item['title'] as String? ?? item['category'] as String? ?? 'Service Complaint';
          final desc = item['description'] as String? ?? '';
          final status = (item['status'] as String? ?? 'pending').toLowerCase();
          final techId = item['technician_id'] as String?;
          final techName = item['technician_name'] as String?;
          String? techPhone = item['technician_phone'] as String?;
          if (techPhone == null || techPhone.isEmpty) {
            techPhone = (techId != null ? techPhoneMap[techId] : null) ??
                (techName != null ? techNamePhoneMap[techName.trim().toLowerCase()] : null);
          }
          final createdAtStr = item['created_at'] as String?;
          final createdAt = createdAtStr != null ? DateTime.tryParse(createdAtStr) ?? DateTime.now() : DateTime.now();
          final hasAmc = item['has_active_amc'] == true;

          final beforeImg = item['before_image_url'] as String?;
          final List<String> photoUrls = [];
          if (beforeImg != null && beforeImg.isNotEmpty) {
            if (beforeImg.contains('|||')) {
              photoUrls.addAll(beforeImg.split('|||'));
            } else {
              photoUrls.add(beforeImg);
            }
          }

          list.add(ServiceRequest(
            requestId: id,
            customerId: customerId.isNotEmpty ? customerId : itemCustId,
            productId: item['product_name'] as String? ?? 'Solar System',
            problemCode: ticketNumber,
            issueCategory: title,
            issueDescription: desc,
            photoUrls: photoUrls,
            scheduledDate: createdAt,
            timeSlot: 'Regular Service Hours',
            technicianId: techId,
            technicianName: techName,
            technicianPhone: techPhone,
            registeredBy: item['source'] == 'customer' ? 'Customer App' : 'Company Staff / Admin',
            status: status,
            warrantyStatus: 'Standard',
            amcStatus: hasAmc ? 'AMC Active' : 'AMC Expired',
            customerLocation: {'latitude': 28.5921, 'longitude': 77.0463},
            customerAddress: {'flat': '', 'street': item['customer_address'] ?? '', 'city': '', 'pincode': ''},
            createdAt: createdAt,
          ));
        }
      } catch (e) {
        print("Error querying complaints in getServiceRequests: $e");
      }

      // 2. Fetch from bookings table if existing
      if (customerId.isNotEmpty) {
        try {
          final bookingsRes = await _supabase
              .from('bookings')
              .select('*, amc_contracts(*, products(*))')
              .eq('customer_id', customerId)
              .order('scheduled_date', ascending: false);

          for (final item in bookingsRes as List) {
            final bookingId = item['id'] as String;
            if (seenIds.contains(bookingId)) continue;
            seenIds.add(bookingId);

            final deviceId = item['device_id'] as String? ?? '';
            final problemCode = item['problem_code'] as String? ?? '#SRV';
            final issueCategory = item['issue_category'] as String? ?? 'Service';
            final issueDescription = item['notes'] as String? ?? '';
            final photoUrls = List<String>.from(item['photo_urls'] ?? []);
            final scheduledDate = DateTime.tryParse(item['scheduled_date'] ?? '') ?? DateTime.now();
            final timeSlot = item['scheduled_slot'] as String? ?? '10:00 AM';
            final assignedTo = item['assigned_technician_id'] as String?;
            final status = item['status'] as String? ?? 'pending';
            final warrantyStatus = (item['warranty_covered'] as bool? ?? false) ? 'Under Warranty' : 'Expired';
            final contractData = item['amc_contracts'] as Map<String, dynamic>? ?? {};

            list.add(ServiceRequest(
              requestId: bookingId,
              customerId: customerId,
            productId: deviceId,
            problemCode: problemCode,
            issueCategory: issueCategory,
            issueDescription: issueDescription,
            photoUrls: photoUrls,
            scheduledDate: scheduledDate,
            timeSlot: timeSlot,
            technicianId: assignedTo,
            status: status,
            warrantyStatus: warrantyStatus,
            amcStatus: contractData['status'] == 'active' ? 'AMC Active' : 'AMC Expired',
            customerLocation: {'latitude': 28.5921, 'longitude': 77.0463},
            customerAddress: Map<String, dynamic>.from(item['location'] ?? {}),
            createdAt: DateTime.tryParse(item['created_at'] ?? '') ?? DateTime.now(),
          ));
        }
      } catch (_) {}
    }
  } catch (e) {
      print("Error in getServiceRequests: $e");
    }

    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<List<Invoice>> getInvoices() async {
    final List<Invoice> allInvoices = [];
    final imp = ImpersonationSession.current;

    String? sessionPhone = imp?.phone ?? SupabaseAuthRepository.loggedInPhone;
    String? sessionEmail = imp?.email ?? _supabase.auth.currentUser?.email;
    String? sessionName = imp?.name;
    if (imp == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        sessionPhone = prefs.getString('customer_session_phone') ?? sessionPhone;
        final sessionUid = prefs.getString('customer_session_uid');
        if ((sessionPhone == null || sessionPhone.isEmpty) && sessionUid != null && sessionUid.startsWith('mock-user-')) {
          sessionPhone = sessionUid.replaceAll('mock-user-', '');
        }
      } catch (_) {}

      final currentUser = _supabase.auth.currentUser;
      if (sessionPhone == null || sessionPhone.isEmpty) {
        sessionPhone = currentUser?.phone ?? currentUser?.userMetadata?['phone']?.toString();
      }

      try {
        final currentUid = currentUser?.id;
        if (currentUid != null && !currentUid.startsWith('mock-user-')) {
          var profile = await _supabase
              .from('customer_profiles')
              .select('full_name, email, phone')
              .eq('id', currentUid)
              .maybeSingle();
          profile ??= await _supabase
                .from('profiles')
                .select('full_name, email, phone')
                .eq('id', currentUid)
                .maybeSingle();
          if (profile != null) {
            sessionEmail = (profile['email'] as String?)?.trim().toLowerCase() ?? sessionEmail;
            sessionName = (profile['full_name'] as String?)?.trim();
            final pPhone = (profile['phone'] as String?)?.replaceAll(RegExp(r'\D'), '');
            if ((sessionPhone == null || sessionPhone.isEmpty) && pPhone != null && pPhone.isNotEmpty) {
              sessionPhone = pPhone;
            }
          }
        }
      } catch (_) {}
    }

    final cleanDigits = (sessionPhone ?? '').replaceAll(RegExp(r'\D'), '');
    final last10 = cleanDigits.length >= 10 ? cleanDigits.substring(cleanDigits.length - 10) : cleanDigits;

    // 1. Resolve Customer IDs
    final allCustomerIds = <String>{};
    if (imp != null && imp.customerId.isNotEmpty) {
      allCustomerIds.add(imp.customerId);
    } else if (_supabase.auth.currentUser?.id != null) {
      allCustomerIds.add(_supabase.auth.currentUser!.id);
    }
    try {
      final resolvedId = await _resolveCustomerId();
      if (resolvedId.isNotEmpty) allCustomerIds.add(resolvedId);
    } catch (_) {}

    if (last10.isNotEmpty) {
      try {
        final custRows = await _supabase
            .from('customers')
            .select('id, phone, customer_name, company_name')
            .or('phone.eq.$cleanDigits,phone.ilike.%$last10');
        for (final c in (custRows as List? ?? [])) {
          allCustomerIds.add(c['id'] as String);
          if (sessionName == null || sessionName.isEmpty) {
            sessionName = c['customer_name'] as String? ?? c['company_name'] as String?;
          }
        }
      } catch (_) {}
    }

    // 2. Fetch direct invoices from public.invoices
    try {
      if (allCustomerIds.isNotEmpty) {
        final response = await _supabase
            .from('invoices')
            .select('*, bookings(*, amc_contracts(*, products(*)))')
            .inFilter('customer_id', allCustomerIds.toList())
            .order('created_at', ascending: false);

        for (final item in (response as List? ?? [])) {
          final invoiceId = item['id'] as String;
          final amount = (item['amount'] as num?)?.toDouble() ?? 0.0;
          final status = item['status'] as String? ?? 'paid';
          final createdAt = DateTime.tryParse(item['created_at']?.toString() ?? '') ?? DateTime.now();

          final bookingData = item['bookings'] as Map<String, dynamic>? ?? {};
          final category = bookingData['issue_category'] as String? ?? 'Service Charge';

          allInvoices.add(Invoice(
            invoiceId: invoiceId,
            customerId: allCustomerIds.first,
            requestId: item['related_booking_id'] as String? ?? '',
            title: 'Invoice for $category',
            date: createdAt,
            dueDate: createdAt.add(const Duration(days: 15)),
            amount: amount,
            status: status,
            lineItems: [
              {'name': 'Service & Repairs', 'qty': 1, 'price': amount},
            ],
          ));
        }
      }
    } catch (e) {
      debugPrint("Error fetching direct invoices: $e");
    }

    // 3. Fetch finalized quotations for products purchased by customer (Tax Invoices)
    try {
      final List<dynamic> quotRows = [];
      final List<String> customerPipeIds = [];
      final Set<String> validCustomerNames = {};

      if (sessionName != null && sessionName.trim().isNotEmpty) {
        validCustomerNames.add(sessionName.trim().toLowerCase());
      }

      // Query customer names & pipelines
      if (allCustomerIds.isNotEmpty) {
        try {
          final custNamesRes = await _supabase
              .from('customers')
              .select('customer_name, company_name, contact_person')
              .inFilter('id', allCustomerIds.toList());
          for (final r in (custNamesRes as List? ?? [])) {
            final cn = (r['customer_name'] as String?)?.trim().toLowerCase();
            final comp = (r['company_name'] as String?)?.trim().toLowerCase();
            final cp = (r['contact_person'] as String?)?.trim().toLowerCase();
            if (cn != null && cn.isNotEmpty) validCustomerNames.add(cn);
            if (comp != null && comp.isNotEmpty) validCustomerNames.add(comp);
            if (cp != null && cp.isNotEmpty) validCustomerNames.add(cp);
          }
        } catch (_) {}

        try {
          final pipeRows = await _supabase
              .from('sales_pipelines')
              .select('id, customer_id')
              .inFilter('customer_id', allCustomerIds.toList());
          customerPipeIds.addAll((pipeRows as List).map((p) => p['id'] as String));
          if (customerPipeIds.isNotEmpty) {
            final qByPipe = await _supabase
                .from('quotations')
                .select('id, quotation_number, customer_name, customer_phone, grand_total, line_items, created_at, order_date, status, pipeline_id, is_final, deleted_at')
                .inFilter('pipeline_id', customerPipeIds);
            quotRows.addAll(qByPipe);
          }
        } catch (_) {}
      }

      // Query by phone (only if not already resolved via pipelines)
      if (last10.isNotEmpty && customerPipeIds.isEmpty) {
        try {
          final qByPhone = await _supabase
              .from('quotations')
              .select('id, quotation_number, customer_name, customer_phone, grand_total, line_items, created_at, order_date, status, pipeline_id, is_final, deleted_at')
              .or('customer_phone.eq.$cleanDigits,customer_phone.ilike.%$last10');
          for (final q in (qByPhone as List? ?? [])) {
            if (last10.isNotEmpty && customerPhoneKey(q['customer_phone']) == last10 &&
                !quotRows.any((existing) => existing['id'] == q['id'])) {
              quotRows.add(q);
            }
          }
        } catch (_) {}
      }

      // A name alone is not enough to link an invoice to this account.
      for (final q in quotRows) {
        if (q['deleted_at'] != null) continue;

        final status = q['status']?.toString().toLowerCase() ?? '';
        final isFinal = q['is_final'] == true || status == 'confirmed' || status == 'won' || status == 'approved' || status == 'completed';
        if (!isFinal) continue;

        final qCustName = (q['customer_name'] as String? ?? '').trim().toLowerCase();
        final qPipeId = q['pipeline_id'] as String?;

        // Strict customer isolation
        if (customerPipeIds.isNotEmpty) {
          if (qPipeId != null && !customerPipeIds.contains(qPipeId)) continue;
          if (qPipeId == null) {
            final isMatch = validCustomerNames.any((vn) => vn == qCustName || vn.contains(qCustName) || qCustName.contains(vn));
            if (!isMatch) continue;
          }
        } else if (validCustomerNames.isNotEmpty) {
          final isMatch = validCustomerNames.any((vn) => vn == qCustName || vn.contains(qCustName) || qCustName.contains(vn));
          if (!isMatch) continue;
        }

        // Never show Le Meridian test quotations to other customers
        if (qCustName.contains('meridian') && !validCustomerNames.any((vn) => vn.contains('meridian'))) {
          continue;
        }

        final qId = q['id'] as String;
        if (allInvoices.any((inv) => inv.invoiceId == qId)) continue;

        final qNum = q['quotation_number'] as String? ?? qId;
        final invNum = qNum.replaceAll('QT', 'INV');
        final grandTotal = (q['grand_total'] as num?)?.toDouble() ?? 0.0;
        final qCreatedAt = DateTime.tryParse(q['order_date']?.toString() ?? q['created_at']?.toString() ?? '') ?? DateTime.now();

        final rawLineItems = (q['line_items'] as List?) ?? [];
        final List<Map<String, dynamic>> lineItems = [];
        String mainProductName = '';

        for (final item in rawLineItems) {
          if (item is Map) {
            final desc = (item['description'] ?? item['item_name'])?.toString() ?? 'Equipment';
            if (mainProductName.isEmpty) mainProductName = desc;
            final qty = ((item['qty'] ?? item['quantity']) as num?)?.toInt() ?? 1;
            final price = ((item['unit_price'] ?? item['rate'] ?? item['item_rate']) as num?)?.toDouble() ??
                ((item['total'] ?? item['amount'] ?? 0) as num).toDouble() / (qty > 0 ? qty : 1);
            lineItems.add({'name': desc, 'qty': qty, 'price': price});
          }
        }

        if (lineItems.isEmpty) {
          lineItems.add({'name': 'Solar / Heat Pump Equipment', 'qty': 1, 'price': grandTotal});
        }

        final title = mainProductName.isNotEmpty ? mainProductName : 'Tax Invoice #$invNum';

        allInvoices.add(Invoice(
          invoiceId: qId,
          customerId: allCustomerIds.isNotEmpty ? allCustomerIds.first : 'customer',
          requestId: q['pipeline_id'] as String? ?? '',
          title: title,
          date: qCreatedAt,
          dueDate: qCreatedAt.add(const Duration(days: 15)),
          amount: grandTotal,
          status: 'paid',
          lineItems: lineItems,
        ));
      }
    } catch (e) {
      debugPrint("Error fetching quotation invoices: $e");
    }

    allInvoices.sort((a, b) => b.date.compareTo(a.date));
    return allInvoices;
  }

  @override
  Future<Technician> getTechnician(String techId) async {
    final response = await _supabase
        .from('profiles')
        .select('full_name, phone')
        .eq('id', techId)
        .limit(1)
        .maybeSingle();

    final name = response?['full_name'] ?? 'Service Technician';
    final phone = response?['phone'] ?? '+919999999999';

    return Technician(
      techId: techId,
      name: name,
      phone: phone,
      avatarUrl:
          'https://api.dicebear.com/7.x/avataaars/svg?seed=${name.replaceAll(' ', '')}',
      vehicleInfo: 'IZYHEAT Service Van',
      rating: 4.9,
      currentLocation: {'latitude': 28.6015, 'longitude': 77.0392},
      isOnline: true,
    );
  }

  @override
  Stream<Technician> listenToTechnicianLocation(String techId) {
    double customerLat = 28.5921;
    double customerLng = 77.0463;
    double startLat = 28.6045;
    double startLng = 77.0315;

    final controller = StreamController<Technician>();
    int step = 0;
    const maxSteps = 12;

    final timer = Timer.periodic(const Duration(seconds: 8), (t) {
      step = (t.tick % maxSteps);
      double fraction = step / (maxSteps - 1);
      double currentLat = startLat + (customerLat - startLat) * fraction;
      double currentLng = startLng + (customerLng - startLng) * fraction;

      controller.add(Technician(
        techId: techId,
        name: 'Technician Marcus',
        phone: '+91 99999 88888',
        avatarUrl: 'https://api.dicebear.com/7.x/avataaars/svg?seed=Marcus',
        vehicleInfo: 'IZYHEAT Service Van',
        rating: 4.8,
        currentLocation: {'latitude': currentLat, 'longitude': currentLng},
        isOnline: true,
      ));
    });

    final channel = _supabase.channel('tech-location-$techId');
    channel.onBroadcast(
      event: 'location-update',
      callback: (payload) {
        final lat = (payload['latitude'] as num?)?.toDouble();
        final lng = (payload['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          controller.add(Technician(
            techId: techId,
            name: 'Technician Marcus',
            phone: '+91 99999 88888',
            avatarUrl: 'https://api.dicebear.com/7.x/avataaars/svg?seed=Marcus',
            vehicleInfo: 'IZYHEAT Service Van',
            rating: 4.8,
            currentLocation: {'latitude': lat, 'longitude': lng},
            isOnline: true,
          ));
        }
      },
    ).subscribe();

    controller.onCancel = () {
      timer.cancel();
      channel.unsubscribe();
    };

    return controller.stream.asBroadcastStream();
  }

  @override
  Future<List<SupportTicket>> getSupportTickets() async {
    return [];
  }

  @override
  Future<void> createServiceRequest(ServiceRequest request) async {
    ImpersonationSession.ensureWritable();
    final customerId = await _resolveCustomerId(createIfMissing: true);

    final customerProfile = await _supabase.from('customers').select().eq('id', customerId).maybeSingle();
    final customerName = customerProfile != null ? customerProfile['customer_name'] : 'Unknown Customer';
    final customerPhone = customerProfile != null ? customerProfile['phone'] : '';

    String productName = request.productId;
    if (productName.isEmpty || (productName.length > 25 && RegExp(r'^[0-9a-fA-F\-]+$').hasMatch(productName.trim()))) {
      try {
        final prod = await _supabase.from('products').select('name, category').eq('id', request.productId).maybeSingle();
        if (prod != null && prod['name'] != null) {
          productName = prod['name'] as String;
        } else {
          productName = 'IZYHEAT Solar System';
        }
      } catch (_) {
        productName = 'IZYHEAT Solar System';
      }
    }

    await _supabase.from('complaints').insert({
      'id': const Uuid().v4(),
      'ticket_number': request.problemCode,
      'customer_id': customerId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'customer_address': '${request.customerAddress['flat']}, ${request.customerAddress['street']}, ${request.customerAddress['city']} - ${request.customerAddress['pincode']}',
      'product_name': productName,
      'has_active_amc': request.amcStatus == 'AMC Active',
      'amc_expiry': request.amcStatus == 'AMC Active' ? 'Active' : 'Expired',
      'priority': 'Medium Priority',
      'title': request.issueCategory,
      'description': request.issueDescription,
      'status': 'pending',
      'source': 'customer',
      'tat_remaining': '24h',
      'before_image_url': request.photoUrls.where((p) => p.trim().isNotEmpty).isNotEmpty
          ? request.photoUrls.where((p) => p.trim().isNotEmpty).join('|||')
          : null,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });

    try {
      await _supabase.from('activity_log').insert({
        'customer_id': customerId,
        'event_type': 'booking_created',
        'title': 'Service Request Submitted',
        'body': 'Your complaint for ${request.issueCategory} has been submitted.',
      });
    } catch (_) {}
  }

  @override
  Future<void> createSupportTicket(SupportTicket ticket) async {
    ImpersonationSession.ensureWritable();
    // support_tickets unlinked
  }

  @override
  Future<void> addSupportMessage(
    String ticketId,
    String text,
    bool isUser,
  ) async {
    ImpersonationSession.ensureWritable();
    // support_tickets unlinked
  }

  @override
  Future<void> payInvoice(String invoiceId) async {
    ImpersonationSession.ensureWritable();
    await _supabase
        .from('invoices')
        .update({
          'status': 'paid',
        })
        .eq('id', invoiceId);

    final currentUser = _supabase.auth.currentUser;
    if (currentUser != null) {
      try {
        await _supabase.from('activity_log').insert({
          'customer_id': currentUser.id,
          'event_type': 'invoice_paid',
          'title': 'Invoice Paid',
          'body': 'Your payment for invoice has been successfully processed.',
          'related_invoice_id': invoiceId,
        });
      } catch (_) {}
    }
  }

  @override
  Future<void> renewAmc(String productId) async {
    ImpersonationSession.ensureWritable();
    final response = await _supabase
        .from('amc_contracts')
        .select('end_date')
        .eq('id', productId)
        .single();

    final currentEndDate = response['end_date'] != null
        ? DateTime.parse(response['end_date'] as String)
        : DateTime.now();

    final newEndDate = currentEndDate.add(const Duration(days: 365));

    await _supabase
        .from('amc_contracts')
        .update({
          'status': 'active',
          'end_date': newEndDate.toIso8601String().split('T')[0],
        })
        .eq('id', productId);

    final currentUser = _supabase.auth.currentUser;
    if (currentUser != null) {
      try {
        await _supabase.from('activity_log').insert({
          'customer_id': currentUser.id,
          'event_type': 'amc_renewed',
          'title': 'AMC Contract Renewed',
          'body': 'Your contract has been extended for 1 year.',
        });
      } catch (_) {}
    }
  }

  @override
  Future<void> requestAmcService({required String productId, String? pipelineId}) async {
    ImpersonationSession.ensureWritable();
    try {
      final customerId = await _resolveCustomerId(createIfMissing: true);
      
      final customerData = await _supabase
          .from('customers')
          .select('customer_name, contact_person, phone')
          .eq('id', customerId)
          .single();
      final custName = customerData['customer_name'] ?? customerData['contact_person'] ?? 'Customer';
      final custPhone = customerData['phone'] ?? '';

      String prodName = 'Product';
      String modelNo = '';
      try {
        final productData = await _supabase
            .from('products')
            .select('name, base_specs')
            .eq('id', productId)
            .maybeSingle();
        if (productData != null) {
          prodName = productData['name']?.toString() ?? 'Product';
          final baseSpecs = productData['base_specs'] as Map<String, dynamic>?;
          modelNo = baseSpecs?['model_number']?.toString() ?? '';
        }
      } catch (_) {}

      final staffResponse = await _supabase
          .from('profiles')
          .select('id')
          .or('role.eq.admin,role.eq.sales_head');

      for (final staff in staffResponse as List) {
        final staffId = staff['id'] as String;
        await _supabase.from('notifications').insert({
          'user_id': staffId,
          'title': 'New AMC Service Request 🛠️',
          'body': 'Customer $custName ($custPhone) has requested AMC service for product $prodName ($modelNo).',
          'type': 'amc_renewal_request',
          'related_pipeline_id': pipelineId,
        });
      }

      final currentUser = _supabase.auth.currentUser;
      if (currentUser != null) {
        await _supabase.from('activity_log').insert({
          'customer_id': currentUser.id,
          'event_type': 'amc_requested',
          'title': 'AMC Service Requested',
          'body': 'You requested AMC service for $prodName. Our team will contact you shortly.',
        });
      }
    } catch (e) {
      print("Error in requestAmcService: $e");
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getActivityLogs() async {
    final targetId = ImpersonationSession.current?.customerId ??
        _supabase.auth.currentUser?.id;
    if (targetId == null || targetId.isEmpty) return [];

    try {
      final response = await _supabase
          .from('activity_log')
          .select()
          .eq('customer_id', targetId)
          .order('created_at', ascending: false)
          .limit(20);
      return List<Map<String, dynamic>>.from(response as List);
    } catch (e) {
      print("Error fetching activity logs: $e");
      return [];
    }
  }
}
