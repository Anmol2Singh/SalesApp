import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/models/profile.dart';

/// Represents an active Admin / Super Admin preview session of a customer account.
/// Never overwrites the admin's real Supabase auth session or SharedPreferences.
class ImpersonatedCustomer {
  final String customerId;
  final String name;
  final String phone;
  final String email;
  final bool isReadOnly;
  final String adminId;
  final String adminName;
  final String adminRole;
  final String returnRoute;
  final DateTime startedAt;
  final String? auditLogId;

  const ImpersonatedCustomer({
    required this.customerId,
    required this.name,
    required this.phone,
    required this.email,
    required this.isReadOnly,
    required this.adminId,
    required this.adminName,
    required this.adminRole,
    required this.returnRoute,
    required this.startedAt,
    this.auditLogId,
  });

  ImpersonatedCustomer copyWith({String? auditLogId}) {
    return ImpersonatedCustomer(
      customerId: customerId,
      name: name,
      phone: phone,
      email: email,
      isReadOnly: isReadOnly,
      adminId: adminId,
      adminName: adminName,
      adminRole: adminRole,
      returnRoute: returnRoute,
      startedAt: startedAt,
      auditLogId: auditLogId ?? this.auditLogId,
    );
  }
}

/// Process-local mirror so repository methods can reliably inspect active
/// impersonation state and enforce read-only write blocking even without a Ref.
class ImpersonationSession {
  ImpersonationSession._();

  static ImpersonatedCustomer? current;

  static bool get isActive => current != null;

  static bool get isReadOnly => current?.isReadOnly == true;

  /// Throws a clear [StateError] whenever a read-only Admin attempts to mutate
  /// customer data inside Customer Preview mode.
  static void ensureWritable() {
    if (isReadOnly) {
      throw StateError(
        'Read-only Admin Preview: Only Super Admins can perform actions on customer accounts.',
      );
    }
  }
}

/// In-memory Riverpod state for active Admin/Super Admin customer view.
final adminImpersonationProvider =
    StateProvider<ImpersonatedCustomer?>((ref) => null);

/// True when an Admin (non-Super Admin) is previewing a customer in read-only mode.
final isAdminReadOnlyViewProvider = Provider<bool>((ref) {
  return ref.watch(adminImpersonationProvider)?.isReadOnly == true;
});

/// Starts an Admin (read-only) or Super Admin (full actions) customer view.
/// Throws [StateError] if called by a non-admin profile.
Future<void> startAdminCustomerView({
  required WidgetRef ref,
  required Profile adminProfile,
  required String customerId,
  required String customerName,
  String? phone,
  String? email,
  String returnRoute = '/customers',
}) async {
  if (!adminProfile.isAdminOrSuperAdmin) {
    throw StateError('Only Admins and Super Admins can view customer accounts.');
  }

  final isSuperAdmin = adminProfile.isSuperAdmin;
  final session = ImpersonatedCustomer(
    customerId: customerId,
    name: customerName.trim().isNotEmpty ? customerName.trim() : 'Customer',
    phone: (phone ?? '').trim(),
    email: (email ?? '').trim(),
    isReadOnly: !isSuperAdmin,
    adminId: adminProfile.id,
    adminName: adminProfile.fullName,
    adminRole: isSuperAdmin ? 'super_admin' : 'admin',
    returnRoute: returnRoute,
    startedAt: DateTime.now(),
  );

  ImpersonationSession.current = session;
  ref.read(adminImpersonationProvider.notifier).state = session;

  // Best-effort audit log entry (never blocks preview if migration isn't run yet).
  try {
    final row = await Supabase.instance.client
        .from('admin_customer_impersonation_logs')
        .insert({
          'admin_id': session.adminId,
          'admin_name': session.adminName,
          'admin_role': session.adminRole,
          'customer_id': session.customerId,
          'customer_name': session.name,
          'access_mode': session.isReadOnly ? 'read_only' : 'full_access',
        })
        .select('id')
        .maybeSingle();
    final logId = row?['id']?.toString();
    if (logId != null &&
        ImpersonationSession.current?.customerId == session.customerId &&
        ImpersonationSession.current?.startedAt == session.startedAt) {
      final updated = session.copyWith(auditLogId: logId);
      ImpersonationSession.current = updated;
      ref.read(adminImpersonationProvider.notifier).state = updated;
    }
  } catch (_) {}
}

/// Ends the active customer preview and returns the route to navigate back to.
Future<String> exitAdminCustomerView(WidgetRef ref) async {
  final current = ImpersonationSession.current ?? ref.read(adminImpersonationProvider);
  final returnRoute = current?.returnRoute ?? '/customers';
  final auditLogId = current?.auditLogId;

  ImpersonationSession.current = null;
  ref.read(adminImpersonationProvider.notifier).state = null;

  if (auditLogId != null && auditLogId.isNotEmpty) {
    try {
      await Supabase.instance.client
          .from('admin_customer_impersonation_logs')
          .update({'ended_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', auditLogId);
    } catch (_) {}
  }

  return returnRoute;
}
