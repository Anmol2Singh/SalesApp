// lib/features/quotation_generator/services/qg_drafts_service.dart

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/qg_proposal_draft.dart';

/// Manages persistence of proposal drafts in Supabase database and local fallback.
/// Strictly persists over database so all devices and Web can access synced drafts.
class QgDraftsService {
  static const String _boxName = 'qg_drafts';
  static Box<dynamic>? _box;

  static SupabaseClient get _supabase => Supabase.instance.client;

  static Future<Box<dynamic>> _getBox() async {
    if (_box != null && _box!.isOpen) {
      return _box!;
    }
    _box = await Hive.openBox(_boxName);
    return _box!;
  }

  /// Returns true for a confirmed cloud save, false for a local-only save.
  /// A failed read must never be treated as empty product specifications.
  static Future<bool> saveDraft(QgProposalDraft draft,
      {SupabaseClient? client}) async {
    draft.draftUpdatedAt = DateTime.now();
    final snapshot =
        jsonDecode(jsonEncode(draft.toJson())) as Map<String, dynamic>;
    var synced = false;
    try {
      final supabase = client ?? _supabase;
      final row = await supabase
          .from('quotations')
          .select('product_specs, updated_at')
          .eq('id', draft.quotationId)
          .single();
      final version = row['updated_at'] as String;
      final specs = Map<String, dynamic>.from(row['product_specs'] as Map);
      specs['qg_proposal_draft'] = snapshot;
      if (snapshot['hasTank'] == true) {
        specs['tank_spec'] = {
          if (specs['tank_spec'] != null)
            ...Map<String, dynamic>.from(specs['tank_spec'] as Map),
          'material': snapshot['tankMaterial'],
          'capacity': snapshot['tankCapacityLitres'],
          'shell_thickness': snapshot['tankShellThickness'],
          'dish_thickness': snapshot['tankDishThickness'],
          'insulation': snapshot['tankInsulation'],
          'is_pressurized': snapshot['isTankPressurized'],
          'specs_table': snapshot['tankSpecs'],
        };
      }

      // An intervening edit invalidates this read/merge. Do not overwrite it.
      await supabase
          .from('quotations')
          .update({'product_specs': specs})
          .eq('id', draft.quotationId)
          .eq('updated_at', version)
          .select('id')
          .single();
      synced = true;
    } catch (e) {
      debugPrint('Proposal cloud save failed: $e');
    }

    try {
      final box = await _getBox();
      await box.put('qg_draft_${draft.quotationId}', snapshot);
    } catch (e) {
      if (!synced) rethrow;
      debugPrint('Proposal local save failed: $e');
    }
    return synced;
  }

  /// Keep a newer offline edit available even if an older cloud copy exists.
  static Future<QgProposalDraft?> loadDraft(
    String quotationId, {
    SupabaseClient? client,
    VoidCallback? onLocalDraft,
  }) async {
    QgProposalDraft? remote;
    try {
      final row = await (client ?? _supabase)
          .from('quotations')
          .select('product_specs')
          .eq('id', quotationId)
          .maybeSingle();
      final specs = row?['product_specs'];
      if (specs is Map && specs['qg_proposal_draft'] is Map) {
        remote = QgProposalDraft.fromJson(
          Map<String, dynamic>.from(specs['qg_proposal_draft'] as Map),
        );
      }
    } catch (e) {
      debugPrint('Proposal cloud load failed: $e');
    }

    try {
      final box = await _getBox();
      final data = box.get('qg_draft_$quotationId');
      if (data is Map) {
        final local = QgProposalDraft.fromJson(Map<String, dynamic>.from(data));
        if (remote == null ||
            local.draftUpdatedAt.isAfter(remote.draftUpdatedAt)) {
          onLocalDraft?.call();
          return local;
        }
      }
    } catch (e) {
      debugPrint('Proposal local load failed: $e');
    }
    return remote;
  }

  /// Checks whether a draft exists for the given quotation.
  static Future<bool> hasDraft(String quotationId,
      {SupabaseClient? client}) async {
    final d = await loadDraft(quotationId, client: client);
    return d != null;
  }

  /// Deletes draft from database and local storage.
  static Future<void> deleteDraft(String quotationId,
      {SupabaseClient? client}) async {
    try {
      final supabase = client ?? _supabase;
      final row = await supabase
          .from('quotations')
          .select('product_specs')
          .eq('id', quotationId)
          .maybeSingle();

      if (row != null && row['product_specs'] is Map) {
        final specs = Map<String, dynamic>.from(row['product_specs'] as Map);
        specs.remove('qg_proposal_draft');
        await supabase
            .from('quotations')
            .update({'product_specs': specs}).eq('id', quotationId);
      }
      debugPrint(
          'QgDraftsService: Deleted database draft for quotation $quotationId');
    } catch (e) {
      debugPrint('QgDraftsService.deleteDraft DB error: $e');
    }

    try {
      final box = await _getBox();
      final key = 'qg_draft_$quotationId';
      await box.delete(key);
    } catch (e) {
      debugPrint('QgDraftsService.deleteDraft local error: $e');
    }
  }
}
