import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salesapp/features/customer_app/data/repositories/app_repositories.dart';
import 'package:salesapp/features/customer_app/data/models/data_models.dart';
import 'package:salesapp/features/customer_app/data/providers/admin_impersonation_provider.dart';

// Repositories Providers
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return SupabaseAuthRepository();
});

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  return SupabaseCustomerRepository();
});

// State & Auth Providers
final authStateProvider = StreamProvider<String?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges;
});

/// Effective customer identity: prefers an active Admin/Super Admin preview
/// session without overwriting the admin's real auth session.
final effectiveCustomerUidProvider = Provider<String?>((ref) {
  final impersonated = ref.watch(adminImpersonationProvider);
  if (impersonated != null) return impersonated.customerId;
  return ref.watch(authStateProvider).valueOrNull;
});

final userProfileProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final repository = ref.watch(authRepositoryProvider);
  final impersonated = ref.watch(adminImpersonationProvider);
  if (impersonated != null) {
    ImpersonationSession.current = impersonated;
    final profile = await repository.getUserProfile();
    return {
      ...profile,
      'displayName': profile['name'] ?? impersonated.name,
      'savedAddresses': profile['savedAddresses'] ?? const <String>[],
    };
  }
  final uid = await ref.watch(authStateProvider.future);
  if (uid == null) return {};
  final profile = await repository.getUserProfile();
  final prefs = await SharedPreferences.getInstance();
  return {
    ...profile,
    'displayName':
        prefs.getString('customer_display_name_$uid') ?? profile['name'],
    'savedAddresses': prefs.getStringList('customer_addresses_$uid') ??
        profile['savedAddresses'] ??
        const <String>[],
  };
});

// Product and Data Lists Providers
final productsProvider = FutureProvider<List<Product>>((ref) {
  final impersonated = ref.watch(adminImpersonationProvider);
  if (impersonated != null) {
    ImpersonationSession.current = impersonated;
    return ref.watch(customerRepositoryProvider).getProducts();
  }
  if (ref.watch(authStateProvider).valueOrNull == null) return const [];
  return ref.watch(customerRepositoryProvider).getProducts();
});

final advertisementProductsProvider = FutureProvider<List<Product>>((ref) {
  if (ref.watch(effectiveCustomerUidProvider) == null) return const [];
  return ref.watch(customerRepositoryProvider).getAdvertisementProducts();
});

final productDetailProvider =
    FutureProvider.family<Product?, String>((ref, productId) async {
  if (ref.watch(effectiveCustomerUidProvider) == null) return null;
  final repository = ref.watch(customerRepositoryProvider);
  try {
    final purchased = await repository.getProducts();
    for (final p in purchased) {
      if (p.productId == productId) return p;
    }
  } catch (_) {}
  try {
    final ads = await repository.getAdvertisementProducts();
    for (final p in ads) {
      if (p.productId == productId) return p;
    }
  } catch (_) {}
  return null;
});

final serviceRequestsProvider = FutureProvider<List<ServiceRequest>>((ref) {
  final impersonated = ref.watch(adminImpersonationProvider);
  if (impersonated != null) {
    ImpersonationSession.current = impersonated;
    return ref.watch(customerRepositoryProvider).getServiceRequests();
  }
  if (ref.watch(authStateProvider).valueOrNull == null) return const [];
  return ref.watch(customerRepositoryProvider).getServiceRequests();
});

final invoicesProvider = FutureProvider<List<Invoice>>((ref) {
  final impersonated = ref.watch(adminImpersonationProvider);
  if (impersonated != null) {
    ImpersonationSession.current = impersonated;
    return ref.watch(customerRepositoryProvider).getInvoices();
  }
  if (ref.watch(authStateProvider).valueOrNull == null) return const [];
  return ref.watch(customerRepositoryProvider).getInvoices();
});

final supportTicketsProvider = FutureProvider<List<SupportTicket>>((ref) {
  if (ref.watch(effectiveCustomerUidProvider) == null) return const [];
  return ref.watch(customerRepositoryProvider).getSupportTickets();
});

// Dynamic Active Technician Provider
final activeTechnicianLocationProvider =
    StreamProvider.family<Technician, String>((ref, techId) {
  return ref
      .watch(customerRepositoryProvider)
      .listenToTechnicianLocation(techId);
});

final activityLogsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  final impersonated = ref.watch(adminImpersonationProvider);
  if (impersonated != null) {
    ImpersonationSession.current = impersonated;
    return ref.watch(customerRepositoryProvider).getActivityLogs();
  }
  if (ref.watch(authStateProvider).valueOrNull == null) return const [];
  return ref.watch(customerRepositoryProvider).getActivityLogs();
});

final notificationsViewedProvider = StateProvider<bool>((ref) {
  ref.watch(effectiveCustomerUidProvider);
  return false;
});
