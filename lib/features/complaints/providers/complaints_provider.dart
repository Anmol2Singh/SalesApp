import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../data/models/complaint_model.dart';
import '../../../core/models/profile.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/services/storage_service.dart';

final complaintsLoadingProvider = StateProvider<bool>((ref) => true);

class ComplaintsNotifier extends StateNotifier<List<Complaint>> {
  final Ref ref;

  ComplaintsNotifier(this.ref) : super([]) {
    _clearStaleCache();
    _loadFromDatabase();
  }

  /// Permanently clean up any legacy local cache so deleted complaints are never resurrected
  Future<void> _clearStaleCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('cached_complaints_v2');
      await prefs.remove('cached_complaints');
    } catch (_) {}
  }

  int _loadVersion = 0;
  Future<void> _loadFromDatabase({bool refresh = false, bool throwOnError = false}) async {
    if (!mounted) return;
    final version = ++_loadVersion;
    ref.read(complaintsLoadingProvider.notifier).state = true;

    try {
      final supabase = ref.read(supabaseClientProvider);
      final response = await supabase.from('complaints').select().order('created_at', ascending: false);
      final dbComplaints = (response as List).map((json) => Complaint.fromJson(json)).toList();

      // Directly update state from Supabase database - no local cache resurrection
      if (!mounted || version != _loadVersion) return;
      state = dbComplaints;
    } catch (e) {
      if (throwOnError) rethrow;
      debugPrint('Error loading complaints from Supabase: $e');
    } finally {
      if (mounted && version == _loadVersion) {
        ref.read(complaintsLoadingProvider.notifier).state = false;
      }
    }
  }

  Future<void> addComplaint(Complaint complaint) async {
    final validId = (complaint.id.startsWith('cmp_') || complaint.id.length < 30)
        ? const Uuid().v4()
        : complaint.id;

    String? publicImageUrl = complaint.beforeImageUrl;

    try {
      final supabase = ref.read(supabaseClientProvider);

      if (complaint.beforeImageUrl != null && complaint.beforeImageUrl!.isNotEmpty) {
        if (complaint.beforeImageUrl!.contains('|||')) {
          final items = complaint.beforeImageUrl!.split('|||');
          final urls = await StorageService.uploadMultipleImages(
            supabase: supabase,
            base64OrPaths: items,
            folder: 'issue_photos',
          );
          if (urls.isNotEmpty) publicImageUrl = urls.join('|||');
        } else if (complaint.beforeImageUrl!.startsWith('data:image')) {
          final uploaded = await StorageService.uploadImage(
            supabase: supabase,
            base64OrPath: complaint.beforeImageUrl!,
            folder: 'issue_photos',
          );
          if (uploaded != null) publicImageUrl = uploaded;
        }
      }

      final updatedComplaint = complaint.copyWith(
        id: validId,
        beforeImageUrl: publicImageUrl,
      );

      state = [updatedComplaint, ...state];

      await supabase.from('complaints').upsert(updatedComplaint.toJson());

      // Cross-module customer details sync
      if (updatedComplaint.customerId.isNotEmpty) {
        try {
          await supabase.from('customers').update({
            if (updatedComplaint.customerName.isNotEmpty) 'customer_name': updatedComplaint.customerName,
            if (updatedComplaint.customerPhone.isNotEmpty) 'phone': updatedComplaint.customerPhone,
            if (updatedComplaint.customerAddress.isNotEmpty) 'address': updatedComplaint.customerAddress,
          }).eq('id', updatedComplaint.customerId);
        } catch (_) {}
      }
    } catch (e) {
      print('Error saving complaint: $e');
    }
  }

  Future<void> updateComplaint(Complaint updatedComplaint) async {
    state = state.map((c) => c.id == updatedComplaint.id ? updatedComplaint : c).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update(updatedComplaint.toJson()).eq('id', updatedComplaint.id);

      // Also sync customer details across modules
      if (updatedComplaint.customerId.isNotEmpty) {
        try {
          await supabase.from('customers').update({
            if (updatedComplaint.customerName.isNotEmpty) 'customer_name': updatedComplaint.customerName,
            if (updatedComplaint.customerPhone.isNotEmpty) 'phone': updatedComplaint.customerPhone,
            if (updatedComplaint.customerAddress.isNotEmpty) 'address': updatedComplaint.customerAddress,
          }).eq('id', updatedComplaint.customerId);
        } catch (_) {}
      }
    } catch (e) {
      print('Error updating complaint in DB: $e');
    }
  }

  Future<void> assignTechnician(String complaintId, TechnicianInfo technician) async {
    state = state.map((c) {
      if (c.id == complaintId) {
        return c.copyWith(
          status: 'assigned',
          technicianId: technician.id,
          technicianName: technician.name,
          technicianAvatarUrl: technician.avatarUrl,
        );
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({
        'status': 'assigned',
        'technician_name': technician.name,
        'technician_avatar_url': technician.avatarUrl,
        'technician_id': (technician.id.trim().isNotEmpty && technician.id.trim() != 'null') ? technician.id.trim() : null,
      }).eq('id', complaintId);
    } catch (e) {
      print('Error assigning technician in DB: $e');
    }
  }

  Future<void> completeComplaint(String complaintId, {String? beforeImage, String? afterImage}) async {
    state = state.map((c) {
      if (c.id == complaintId) {
        return c.copyWith(
          status: 'closed',
          beforeImageUrl: beforeImage ?? c.beforeImageUrl,
          afterImageUrl: afterImage ?? c.afterImageUrl,
        );
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({
        'status': 'closed',
        if (beforeImage != null) 'before_image_url': beforeImage,
        if (afterImage != null) 'after_image_url': afterImage,
      }).eq('id', complaintId);
    } catch (_) {}
  }

  Future<void> saveCustomerSignature(String complaintId, String signatureUrl) async {
    state = state.map((c) {
      if (c.id == complaintId) {
        return c.copyWith(
          customerSignatureUrl: signatureUrl,
        );
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({
        'customer_signature_url': signatureUrl,
      }).eq('id', complaintId);
    } catch (_) {}
  }

  Future<void> saveTechnicianSignature(String complaintId, String signatureUrl) async {
    state = state.map((c) {
      if (c.id == complaintId) {
        return c.copyWith(
          technicianSignatureUrl: signatureUrl,
        );
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({
        'technician_signature_url': signatureUrl,
      }).eq('id', complaintId);
    } catch (_) {}
  }

  Future<void> updateAfterPhoto(String complaintId, String photoUrl) async {
    String? publicUrl = photoUrl;
    try {
      final supabase = ref.read(supabaseClientProvider);
      if (photoUrl.startsWith('data:image')) {
        final uploaded = await StorageService.uploadImage(
          supabase: supabase,
          base64OrPath: photoUrl,
          folder: 'issue_photos',
        );
        if (uploaded != null) publicUrl = uploaded;
      }
    } catch (_) {}

    String? newValue;
    state = state.map((c) {
      if (c.id == complaintId) {
        final existing = c.afterImageUrl;
        newValue = (existing != null && existing.isNotEmpty) ? '$existing|||$publicUrl' : publicUrl;
        return c.copyWith(
          afterImageUrl: newValue,
        );
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({
        'after_image_url': newValue,
      }).eq('id', complaintId);
    } catch (_) {}
  }

  Future<void> removeAfterPhoto(String complaintId, int index) async {
    String? newValue;
    state = state.map((c) {
      if (c.id == complaintId) {
        final existing = c.afterImageUrl;
        if (existing != null && existing.isNotEmpty) {
          final parts = existing.split('|||').toList();
          if (index >= 0 && index < parts.length) {
            parts.removeAt(index);
          }
          newValue = parts.join('|||');
          if (newValue!.isEmpty) newValue = null;
        }
        return c.copyWith(afterImageUrl: newValue);
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({
        'after_image_url': newValue,
      }).eq('id', complaintId);
    } catch (_) {}
  }

  Future<void> approveComplaint(String complaintId) async {
    state = state.map((c) {
      if (c.id == complaintId) {
        return c.copyWith(status: 'closed');
      }
      return c;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaints').update({'status': 'closed'}).eq('id', complaintId);
    } catch (_) {}
  }

  Future<void> deleteComplaint(String complaintId) async {
    state = state.where((c) => c.id != complaintId).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      // Cascading clean up any linked part orders first
      try {
        await supabase.from('complaint_part_orders').delete().eq('complaint_id', complaintId);
      } catch (_) {}

      // Delete the complaint from Supabase database
      await supabase.from('complaints').delete().eq('id', complaintId);
    } catch (e) {
      debugPrint('Error deleting complaint from Supabase: $e');
    }
  }

  Future<void> load({bool refresh = false, bool throwOnError = false}) async {
    await _loadFromDatabase(refresh: refresh, throwOnError: throwOnError);
  }
}

final complaintsProvider = StateNotifierProvider<ComplaintsNotifier, List<Complaint>>((ref) {
  return ComplaintsNotifier(ref);
});

final productsListProvider = FutureProvider<List<String>>((ref) async {
  try {
    final supabase = ref.watch(supabaseClientProvider);
    final response = await supabase
        .from('products')
        .select('name')
        .eq('is_active', true)
        .isFilter('deleted_at', null);
    if (response.isNotEmpty) {
      final names = (response as List).map((p) => p['name'] as String? ?? '').where((n) => n.isNotEmpty).toList();
      if (names.isNotEmpty) return names;
    }
  } catch (_) {}
  return ['Heat Pump', 'Boom Barrier', 'Solar Water Heater System'];
});

final customerPurchasedProductsProvider = FutureProvider.family<List<String>, String>((ref, customerId) async {
  if (customerId.isEmpty) return [];
  final Set<String> purchased = {};
  final supabase = ref.watch(supabaseClientProvider);

  // 1. From sales_pipelines (matching customer_id and joining products)
  try {
    final pipelinesRes = await supabase
        .from('sales_pipelines')
        .select('products(name)')
        .eq('customer_id', customerId)
        .or('status.eq.completed,current_step.eq.completed');
    for (final row in pipelinesRes as List) {
      final prod = row['products'] as Map<String, dynamic>?;
      if (prod != null && prod['name'] != null) {
        final name = (prod['name'] as String).trim();
        if (name.isNotEmpty) purchased.add(name);
      }
    }
  } catch (_) {}

  // 2. From amc_contracts (matching customer_id and joining products)
  try {
    final amcRes = await supabase
        .from('amc_contracts')
        .select('products(name)')
        .eq('customer_id', customerId);
    for (final row in amcRes as List) {
      final prod = row['products'] as Map<String, dynamic>?;
      if (prod != null && prod['name'] != null) {
        final name = (prod['name'] as String).trim();
        if (name.isNotEmpty) purchased.add(name);
      }
    }
  } catch (_) {}

  // 3. From bookings (matching customer_id and joining amc_contracts -> products)
  try {
    final bookingsRes = await supabase
        .from('bookings')
        .select('amc_contracts(products(name))')
        .eq('customer_id', customerId);
    for (final row in bookingsRes as List) {
      final amc = row['amc_contracts'] as Map<String, dynamic>?;
      final prod = amc?['products'] as Map<String, dynamic>?;
      if (prod != null && prod['name'] != null) {
        final name = (prod['name'] as String).trim();
        if (name.isNotEmpty) purchased.add(name);
      }
    }
  } catch (_) {}

  // 4. From old customer records (stored in customers.notes)
  try {
    final custRes = await supabase
        .from('customers')
        .select('notes')
        .eq('id', customerId)
        .maybeSingle();
    final notes = custRes?['notes'] as String? ?? '';
    if (notes.contains('[OLD_CUSTOMER_DATA:')) {
      final sIdx = notes.indexOf('[OLD_CUSTOMER_DATA:') + '[OLD_CUSTOMER_DATA:'.length;
      final eIdx = notes.lastIndexOf(']');
      if (eIdx > sIdx) {
        final jsonStr = notes.substring(sIdx, eIdx).trim();
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        final prods = decoded['products'] as List? ?? [];
        for (final p in prods) {
          final pName = (p['name'] as String? ?? '').trim();
          if (pName.isNotEmpty) purchased.add(pName);
        }
      }
    }
  } catch (_) {}

  final list = purchased.toList()..sort();
  return list;
});


Future<String> generateNextTicketNumber(dynamic ref) async {
  final now = DateTime.now();
  final yrShort = (now.year % 100).toString();
  final nextYrShort = ((now.year + 1) % 100).toString();
  final fyPrefix = '#CMP/$yrShort-$nextYrShort/';

  try {
    final supabase = ref.read(supabaseClientProvider);
    final response = await supabase
        .from('complaints')
        .select('ticket_number')
        .like('ticket_number', '$fyPrefix%')
        .order('created_at', ascending: false)
        .limit(1);

    if (response.isNotEmpty) {
      final lastTicket = response.first['ticket_number'] as String? ?? '';
      final parts = lastTicket.split('/');
      if (parts.length == 3) {
        final lastSeq = int.tryParse(parts[2]) ?? 0;
        final nextSeq = (lastSeq + 1).toString().padLeft(4, '0');
        return '$fyPrefix$nextSeq';
      }
    }
  } catch (_) {}

  return '${fyPrefix}0001';
}

final availableTechniciansProvider = FutureProvider<List<TechnicianInfo>>((ref) async {
  final Map<String, TechnicianInfo> techMap = {};
  try {
    final supabase = ref.watch(supabaseClientProvider);
    
    // 1. Fetch from technicians table (only active rows)
    try {
      final techsResponse = await supabase.from('technicians').select();
      if (techsResponse.isNotEmpty) {
        for (final json in (techsResponse as List)) {
          final id = json['id'] as String? ?? '';
          final rawEmail = json['email'] as String?;
          final status = json['status'] as String? ?? 'Available';
          if (status.toLowerCase() == 'inactive' || status.toLowerCase() == 'deleted') {
            continue;
          }
          final normEmail = rawEmail?.trim().toLowerCase();
          final key = (normEmail != null && normEmail.isNotEmpty) ? normEmail : id;
          if (key.isEmpty) continue;

          techMap[key] = TechnicianInfo(
            id: id,
            name: json['name'] as String? ?? 'Staff Tech',
            email: rawEmail,
            phone: json['phone'] as String?,
            plainPassword: json['password'] as String?,
            avatarUrl: json['avatar_url'] as String? ?? '',
            status: status,
            distance: 'Nearby',
            activeTasksCount: json['active_tasks_count'] as int? ?? 0,
            rating: (json['rating'] as num?)?.toDouble() ?? 4.9,
          );
        }
      }
    } catch (_) {}

    // 2. Fetch from profiles table (authenticated staff with technician role who are active and not deleted)
    try {
      final profilesResponse = await supabase
          .from('profiles')
          .select()
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .or('role.eq.technician,roles.cs.{"technician"}');
          
      if (profilesResponse.isNotEmpty) {
        for (var json in (profilesResponse as List)) {
          final id = json['id'] as String? ?? '';
          final rawEmail = json['email'] as String?;
          final normEmail = rawEmail?.trim().toLowerCase();
          final key = (normEmail != null && normEmail.isNotEmpty) ? normEmail : id;
          if (key.isEmpty) continue;

          if (techMap.containsKey(key)) {
            // MERGE: Prefer the Auth user UID from profiles and combine non-empty info
            final existing = techMap[key]!;
            final mergedPhone = (existing.phone != null && existing.phone!.trim().isNotEmpty)
                ? existing.phone
                : (json['phone'] as String?);
            final mergedPass = (existing.plainPassword != null && existing.plainPassword!.isNotEmpty)
                ? existing.plainPassword
                : (json['plain_password'] as String?);
            final mergedName = (existing.name.isNotEmpty && existing.name != 'Staff Tech')
                ? existing.name
                : (json['full_name'] as String? ?? 'Staff Tech');

            techMap[key] = existing.copyWith(
              id: id.isNotEmpty ? id : existing.id,
              name: mergedName,
              phone: mergedPhone,
              plainPassword: mergedPass,
            );
          } else {
            // Also check if existing technician matches by ID
            final matchById = techMap.values.where((t) => t.id == id).firstOrNull;
            if (matchById != null) {
              final existingKey = (matchById.email?.trim().toLowerCase().isNotEmpty == true)
                  ? matchById.email!.trim().toLowerCase()
                  : matchById.id;
              final mergedPhone = (matchById.phone != null && matchById.phone!.trim().isNotEmpty)
                  ? matchById.phone
                  : (json['phone'] as String?);
              final mergedPass = (matchById.plainPassword != null && matchById.plainPassword!.isNotEmpty)
                  ? matchById.plainPassword
                  : (json['plain_password'] as String?);
              final mergedName = (matchById.name.isNotEmpty && matchById.name != 'Staff Tech')
                  ? matchById.name
                  : (json['full_name'] as String? ?? 'Staff Tech');

              techMap[existingKey] = matchById.copyWith(
                id: id,
                name: mergedName,
                phone: mergedPhone,
                plainPassword: mergedPass,
              );
            } else {
              techMap[key] = TechnicianInfo(
                id: id,
                name: json['full_name'] as String? ?? 'Staff Tech',
                email: rawEmail,
                phone: json['phone'] as String?,
                plainPassword: json['plain_password'] as String?,
                avatarUrl: '',
                status: 'Available',
                distance: 'Nearby',
                activeTasksCount: 0,
                rating: 4.9,
              );
            }
          }
        }
      }
    } catch (_) {}

    // 3. Purge any technician from techMap whose profile is deactivated or soft-deleted
    try {
      final inactiveProfiles = await supabase
          .from('profiles')
          .select('id, email')
          .or('is_active.eq.false,deleted_at.not.is.null');

      for (final p in (inactiveProfiles as List)) {
        final pId = p['id'] as String?;
        final pEmail = (p['email'] as String?)?.trim().toLowerCase();
        if (pId != null && pId.isNotEmpty) {
          techMap.removeWhere((k, v) => v.id == pId);
        }
        if (pEmail != null && pEmail.isNotEmpty) {
          techMap.remove(pEmail);
          techMap.removeWhere((k, v) => v.email?.trim().toLowerCase() == pEmail);
        }
      }
    } catch (_) {}
    
    final allTechs = techMap.values.toList();
    allTechs.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return allTechs;
  } catch (_) {
    return techMap.values.toList();
  }
});


class ErrorCodesNotifier extends StateNotifier<List<ErrorCodeItem>> {
  final Ref ref;

  ErrorCodesNotifier(this.ref) : super([]) {
    load();
  }

  Future<void> load() async {
    final defaultCodes = [
      ErrorCodeItem(id: '1', code: 'E01', description: 'Compressor Overheating / Thermal Trip'),
      ErrorCodeItem(id: '2', code: 'E02', description: 'Low Water Flow Rate / Circulation Error'),
      ErrorCodeItem(id: '3', code: 'E03', description: 'High Refrigerant Pressure Cutoff'),
      ErrorCodeItem(id: '4', code: 'E04', description: 'Ambient Temperature Sensor Fault'),
      ErrorCodeItem(id: '5', code: 'E05', description: 'Inverter Communication Error'),
      ErrorCodeItem(id: '6', code: 'E06', description: 'Water Leakage Detected'),
      ErrorCodeItem(id: '7', code: 'E07', description: 'Power Voltage Fluctuation / Under-voltage'),
    ];

    try {
      final supabase = ref.read(supabaseClientProvider);
      final res = await supabase.from('complaint_error_codes').select().order('code');
      if (res.isNotEmpty) {
        state = (res as List).map((j) => ErrorCodeItem.fromJson(j)).toList();
        return;
      }
    } catch (_) {}

    if (state.isEmpty) {
      state = defaultCodes;
    }
  }

  Future<void> addErrorCode(String code, String description) async {
    final newItem = ErrorCodeItem(
      id: const Uuid().v4(),
      code: code.trim().toUpperCase(),
      description: description.trim(),
    );
    state = [...state, newItem];

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaint_error_codes').insert(newItem.toJson());
    } catch (e) {
      print('Error adding error code: $e');
    }
  }

  Future<void> updateErrorCode(String id, String code, String description) async {
    final cleanCode = code.trim().toUpperCase();
    final cleanDesc = description.trim();
    state = state.map((item) {
      if (item.id == id) {
        return ErrorCodeItem(id: id, code: cleanCode, description: cleanDesc);
      }
      return item;
    }).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaint_error_codes').update({
        'code': cleanCode,
        'description': cleanDesc,
      }).eq('id', id);
    } catch (e) {
      print('Error updating error code: $e');
    }
  }

  Future<void> deleteErrorCode(String id) async {
    state = state.where((item) => item.id != id).toList();

    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('complaint_error_codes').delete().eq('id', id);
    } catch (e) {
      print('Error deleting error code: $e');
    }
  }
}

final errorCodesProvider = StateNotifierProvider<ErrorCodesNotifier, List<ErrorCodeItem>>((ref) {
  return ErrorCodesNotifier(ref);
});

/// Multi-factor matcher to robustly check if a task (complaint/installation)
/// is assigned to a technician profile.
bool isTaskAssignedToTechnician({
  required Profile? profile,
  List<TechnicianInfo>? availableTechnicians,
  required String? technicianId,
  required String? technicianName,
  String? notes,
}) {
  if (profile == null) return false;

  final pId = profile.id.trim();
  final pName = profile.fullName.trim().toLowerCase();
  final pEmail = profile.email.trim().toLowerCase();
  final pPhone = (profile.phone ?? '').trim().replaceAll(RegExp(r'[^\d]'), '');

  final tId = (technicianId ?? '').trim();
  final tName = (technicianName ?? '').trim().toLowerCase();
  final tNotes = (notes ?? '').toLowerCase();

  // 1. Direct ID match
  if (tId.isNotEmpty && tId == pId) return true;

  // 2. Available technicians table ID match
  final matchingIds = <String>{if (pId.isNotEmpty) pId};
  final matchingNames = <String>{if (pName.isNotEmpty) pName};

  if (availableTechnicians != null && availableTechnicians.isNotEmpty) {
    for (final tech in availableTechnicians) {
      final techId = tech.id.trim();
      final techEmail = (tech.email ?? '').trim().toLowerCase();
      final techPhone = (tech.phone ?? '').trim().replaceAll(RegExp(r'[^\d]'), '');
      final techName = tech.name.trim().toLowerCase();

      final matchesTech = (techId.isNotEmpty && techId == pId) ||
          (pEmail.isNotEmpty && techEmail.isNotEmpty && techEmail == pEmail) ||
          (pPhone.length >= 7 && techPhone.length >= 7 && techPhone == pPhone) ||
          (pName.isNotEmpty &&
              techName.isNotEmpty &&
              (techName == pName || techName.contains(pName) || pName.contains(techName)));

      if (matchesTech) {
        if (techId.isNotEmpty) matchingIds.add(techId);
        if (techName.isNotEmpty) matchingNames.add(techName);
      }
    }
  }

  if (tId.isNotEmpty && matchingIds.contains(tId)) return true;

  // 3. Name match across matched names & profile name
  if (tName.isNotEmpty) {
    for (final name in matchingNames) {
      if (tName == name || tName.contains(name) || name.contains(tName)) {
        return true;
      }
    }

    // Tokenized word matching (e.g. "Sohail" matches "Sohail Chiplunkar")
    final pTokens = pName.split(RegExp(r'\s+')).where((tok) => tok.length >= 3).toList();
    final tTokens = tName.split(RegExp(r'\s+')).where((tok) => tok.length >= 3).toList();
    for (final pTok in pTokens) {
      for (final tTok in tTokens) {
        if (pTok == tTok) return true;
      }
    }
  }

  // 4. Email match in name or notes
  if (pEmail.isNotEmpty) {
    if (tName.contains(pEmail) || tNotes.contains(pEmail)) return true;
  }

  // 5. Phone match in notes
  if (pPhone.length >= 7) {
    final digitsInNotes = tNotes.replaceAll(RegExp(r'[^\d]'), '');
    if (digitsInNotes.contains(pPhone)) return true;
  }

  // 6. Name match in notes
  if (pName.isNotEmpty && tNotes.contains(pName)) return true;

  return false;
}

