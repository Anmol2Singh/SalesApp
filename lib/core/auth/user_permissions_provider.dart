// lib/core/auth/user_permissions_provider.dart

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/profile.dart';
import '../providers/supabase_provider.dart';
import '../../features/auth/providers/auth_provider.dart';
import 'permission_registry.dart';

/// Immutable snapshot of resolved permissions for a given [Profile].
class ResolvedPermissions {
  final Profile? profile;
  final Map<String, bool> overrides;

  const ResolvedPermissions({
    required this.profile,
    required this.overrides,
  });

  /// Returns true if [key] is allowed for this user.
  /// Explicit override wins over role default (except `admin.app_releases`
  /// which always requires Super Admin).
  bool can(String key) {
    if (profile == null) return false;
    if (key == PermissionKeys.adminAppReleases) {
      return profile!.isSuperAdmin;
    }
    if (profile!.isSuperAdmin) {
      // Super Admins always retain full access unless explicitly non-critical.
      // Never lock a Super Admin out of admin panel or access control.
      if (key == PermissionKeys.adminAccessControl ||
          key == PermissionKeys.adminPanelAccess) {
        return true;
      }
    }
    if (overrides.containsKey(key)) {
      return overrides[key]!;
    }
    return PermissionRegistry.defaultFor(key, profile);
  }

  /// Whether [key] has an explicit per-user override in DB.
  bool isOverridden(String key) => overrides.containsKey(key);

  /// The explicit override value, or null if using role default.
  bool? overrideOf(String key) => overrides[key];

  int get overrideCount => overrides.length;
}

class PermissionAuditEntry {
  final String id;
  final String userId;
  final String permissionKey;
  final String action; // 'granted', 'revoked', 'reset'
  final bool? oldValue;
  final bool? newValue;
  final String? changedBy;
  final DateTime changedAt;

  const PermissionAuditEntry({
    required this.id,
    required this.userId,
    required this.permissionKey,
    required this.action,
    this.oldValue,
    this.newValue,
    this.changedBy,
    required this.changedAt,
  });

  factory PermissionAuditEntry.fromJson(Map<String, dynamic> json) {
    return PermissionAuditEntry(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      permissionKey: json['permission_key']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
      oldValue: json['old_value'] as bool?,
      newValue: json['new_value'] as bool?,
      changedBy: json['changed_by']?.toString(),
      changedAt: json['changed_at'] != null
          ? (DateTime.tryParse(json['changed_at'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

const String _kOverridesCachePrefix = 'user_perm_overrides_v1_';

/// Loads explicit permission overrides for the currently signed-in user.
/// Gracefully falls back to cached overrides or empty map (role defaults) if
/// offline or if the migration has not yet been applied.
final currentUserOverridesProvider =
    FutureProvider<Map<String, bool>>((ref) async {
  final profile = ref.watch(currentProfileProvider);
  if (profile == null || profile.id.isEmpty) return const {};

  final supabase = ref.watch(supabaseClientProvider);
  final cacheKey = '$_kOverridesCachePrefix${profile.id}';

  try {
    final res = await supabase
        .from('user_permissions')
        .select('permission_key, is_allowed')
        .eq('user_id', profile.id);

    final map = <String, bool>{};
    for (final row in (res as List<dynamic>)) {
      final k = row['permission_key']?.toString();
      final v = row['is_allowed'];
      if (k != null && v is bool) {
        map[k] = v;
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(cacheKey, jsonEncode(map));
    } catch (_) {}

    return map;
  } catch (_) {
    // Offline or table not migrated yet: read local cache safely
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded.map((k, v) => MapEntry(k, v == true));
      }
    } catch (_) {}
    return const {};
  }
});

/// Combined permissions resolver for the currently authenticated user.
final currentUserPermissionsProvider = Provider<ResolvedPermissions>((ref) {
  final profile = ref.watch(currentProfileProvider);
  final overrides =
      ref.watch(currentUserOverridesProvider).valueOrNull ?? const {};
  return ResolvedPermissions(profile: profile, overrides: overrides);
});

/// Convenience provider to check a single permission key reactively.
final hasPermissionProvider = Provider.family<bool, String>((ref, key) {
  return ref.watch(currentUserPermissionsProvider).can(key);
});

/// Fetches explicit overrides for any specific user (used by Admin Control Panel).
final userOverridesProvider =
    FutureProvider.family<Map<String, bool>, String>((ref, userId) async {
  if (userId.isEmpty) return const {};
  final supabase = ref.watch(supabaseClientProvider);
  final res = await supabase
      .from('user_permissions')
      .select('permission_key, is_allowed')
      .eq('user_id', userId);

  final map = <String, bool>{};
  for (final row in (res as List<dynamic>)) {
    final k = row['permission_key']?.toString();
    final v = row['is_allowed'];
    if (k != null && v is bool) {
      map[k] = v;
    }
  }
  return map;
});

/// Counts custom overrides per user_id for quick badges in the User Directory.
final allUserOverrideCountsProvider =
    FutureProvider<Map<String, int>>((ref) async {
  final supabase = ref.watch(supabaseClientProvider);
  try {
    final res = await supabase.from('user_permissions').select('user_id');
    final counts = <String, int>{};
    for (final row in (res as List<dynamic>)) {
      final uid = row['user_id']?.toString();
      if (uid != null && uid.isNotEmpty) {
        counts[uid] = (counts[uid] ?? 0) + 1;
      }
    }
    return counts;
  } catch (_) {
    return const {};
  }
});

/// Fetches recent permission audit history for a specific user.
final userPermissionAuditProvider =
    FutureProvider.family<List<PermissionAuditEntry>, String>(
        (ref, userId) async {
  if (userId.isEmpty) return const [];
  final supabase = ref.watch(supabaseClientProvider);
  final res = await supabase
      .from('user_permissions_audit')
      .select()
      .eq('user_id', userId)
      .order('changed_at', ascending: false)
      .limit(100);

  return (res as List<dynamic>)
      .map((e) => PermissionAuditEntry.fromJson(e as Map<String, dynamic>))
      .toList();
});

/// Repository/service for saving granular permission overrides atomically.
class UserPermissionsService {
  final Ref _ref;
  const UserPermissionsService(this._ref);

  /// Saves a batch of upserts and deletes (reverts to role default) for [userId].
  Future<void> saveBatch({
    required String userId,
    required Map<String, bool> upserts,
    required List<String> deletes,
  }) async {
    final supabase = _ref.read(supabaseClientProvider);
    final currentUserId = _ref.read(currentProfileProvider)?.id;

    final upsertList = upserts.entries
        .map((e) => {
              'permission_key': e.key,
              'is_allowed': e.value,
            })
        .toList();

    try {
      await supabase.rpc('save_user_permissions_batch', params: {
        'p_user_id': userId,
        'p_upserts': upsertList,
        'p_deletes': deletes,
      });
    } catch (rpcError) {
      // Fallback: direct table operations if RPC isn't yet deployed
      if (deletes.isNotEmpty) {
        await supabase
            .from('user_permissions')
            .delete()
            .eq('user_id', userId)
            .inFilter('permission_key', deletes);
      }
      if (upserts.isNotEmpty) {
        final rows = upserts.entries
            .map((e) => {
                  'user_id': userId,
                  'permission_key': e.key,
                  'is_allowed': e.value,
                  'updated_by': currentUserId,
                  'updated_at': DateTime.now().toUtc().toIso8601String(),
                })
            .toList();
        await supabase
            .from('user_permissions')
            .upsert(rows, onConflict: 'user_id,permission_key');
      }
    }

    // Refresh providers
    _ref.invalidate(userOverridesProvider(userId));
    _ref.invalidate(allUserOverrideCountsProvider);
    _ref.invalidate(userPermissionAuditProvider(userId));
    if (userId == currentUserId) {
      _ref.invalidate(currentUserOverridesProvider);
    }
  }
}

final userPermissionsServiceProvider = Provider<UserPermissionsService>((ref) {
  return UserPermissionsService(ref);
});
