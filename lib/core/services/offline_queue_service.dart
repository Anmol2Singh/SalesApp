// lib/core/services/offline_queue_service.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../providers/supabase_provider.dart';
import 'customer_contact_check.dart';
import '../../features/customers/providers/customers_provider.dart';

final offlineQueueProvider = Provider<OfflineQueueService>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  var active = true;
  ref.onDispose(() => active = false);
  return OfflineQueueService(
    supabase,
    onStatus: (status) {
      if (active) ref.read(syncStatusProvider.notifier).state = status;
    },
    onCustomerSynced: () {
      if (active) ref.invalidate(customersNotifierProvider);
    },
  );
});

final syncStatusProvider =
    StateProvider<SyncStatus>((ref) => SyncStatus.online);

enum SyncStatus { online, offline, error }

class OfflineQueueService {
  final SupabaseClient _supabase;
  final ValueChanged<SyncStatus>? onStatus;
  final VoidCallback? onCustomerSynced;
  Future<bool>? _processing;

  OfflineQueueService(this._supabase, {this.onStatus, this.onCustomerSynced});

  Box get _box => Hive.box('offline_write_queue');

  bool get hasPendingSync => _box.isNotEmpty;

  List<Map<String, dynamic>> get queue {
    return _box.values
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> queueWrite(String action, Map<String, dynamic> data) async {
    final owner = _supabase.auth.currentUser?.id;
    if (owner == null) throw StateError('Sign in before saving offline.');
    if (action == 'create_customer') {
      final phone = customerPhoneKey(data['phone']);
      final email = data['email']?.toString().toLowerCase() ?? '';
      for (final entry in queue) {
        if (entry['action'] != action) continue;
        final pending = entry['data'];
        if (pending is! Map) continue;
        if (pending['created_by'] == owner &&
            ((phone.isNotEmpty &&
                    phone == customerPhoneKey(pending['phone'])) ||
                (email.isNotEmpty &&
                    email == pending['email']?.toString().toLowerCase()))) {
          throw StateError('This contact is already waiting to sync.');
        }
      }
    }
    await _box.add({
      'owner': owner,
      'action': action,
      'data': data,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    debugPrint("Queued offline write operation: $action");
  }

  Future<bool> processQueue() {
    return _processing ??= _flush().whenComplete(() => _processing = null);
  }

  Future<bool> _flush() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return false;
    bool changed = false;
    bool needsReview = false;
    try {
      if (_box.isNotEmpty) onStatus?.call(SyncStatus.offline);
      for (final key in _box.keys.toList()) {
        try {
          final item = Map<String, dynamic>.from(_box.get(key) as Map);
          final data = Map<String, dynamic>.from(item['data'] as Map);
          final action = item['action'];
          // Older customer entries only stored the user in created_by.
          final owner = item['owner'] ?? data['created_by'];
          if (owner == null) throw StateError('Missing offline entry owner.');
          if (owner != userId) continue;
          if (_supabase.auth.currentUser?.id != userId) return false;
          final id = data['id'] as String;
          if (id.isEmpty) throw StateError('Missing offline record id.');

          if (action == 'create_customer') {
            if (data['created_by'] != userId)
              throw StateError('Owner mismatch.');
            // A prior insert may have succeeded before the connection dropped.
            // A retry must not overwrite edits made on the server in the meantime.
            final stored = await _supabase
                .from('customers')
                .select('id, created_by')
                .eq('id', id)
                .maybeSingle();
            if (stored == null) {
              final duplicate = await findExistingCustomer(
                _supabase,
                phone: data['phone'] ?? '',
                email: data['email'] ?? '',
              );
              if (duplicate != null)
                throw StateError('Contact already exists.');
              if (_supabase.auth.currentUser?.id != userId) return false;
              await _supabase
                  .from('customers')
                  .insert(data)
                  .select('id')
                  .single();
            } else if (stored['created_by'] != userId) {
              throw StateError('Offline record conflict.');
            }
            changed = true;
          } else if (action == 'update_pipeline_step') {
            // Preserve the order of dependent pipeline updates on any failure.
            if (needsReview) continue;
            await _supabase
                .from('sales_pipelines')
                .update(data)
                .eq('id', id)
                .select('id')
                .single();
          } else {
            throw StateError('Unsupported offline action.');
          }
          // Acknowledge only a confirmed write. Keep every failed entry for retry.
          await _box.delete(key);
        } on StateError {
          // A conflict must not prevent other independent customers syncing.
          needsReview = true;
        } on TypeError {
          // Retain legacy or malformed entries for review.
          needsReview = true;
        } on PostgrestException catch (error) {
          if (error.code != '23505') rethrow;
          needsReview = true;
        }
      }
      onStatus?.call(needsReview ? SyncStatus.error : SyncStatus.online);
      return !needsReview;
    } catch (e) {
      debugPrint('Offline sync paused: ${e.runtimeType}');
      onStatus?.call(SyncStatus.error);
      return false;
    } finally {
      if (changed) onCustomerSynced?.call();
    }
  }
}
