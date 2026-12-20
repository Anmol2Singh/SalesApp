// lib/features/installations/screens/installation_details_screen.dart

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/models/installation_model.dart';
import '../providers/installations_provider.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../../core/models/user_role.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/notification_backend_helper.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/widgets/pdf_preview_screen.dart';
import '../../complaints/widgets/signature_pad_widget.dart';
import '../services/installation_pdf_service.dart';
import 'package:printing/printing.dart';
import '../../quotation_generator/models/qg_noc_builder_state.dart';
import '../../quotation_generator/models/qg_noc_document.dart';
import '../../quotation_generator/data/qg_noc_repository.dart';
import '../../quotation_generator/services/pdf_noc_builder.dart';
import '../../quotation_generator/ui/widgets/noc_signatures_dialog.dart';
import '../../quotation_generator/ui/widgets/noc_copy_picker_dialog.dart';

class InstallationDetailsScreen extends ConsumerStatefulWidget {
  final String installationId;

  const InstallationDetailsScreen({super.key, required this.installationId});

  @override
  ConsumerState<InstallationDetailsScreen> createState() =>
      _InstallationDetailsScreenState();
}

class _InstallationDetailsScreenState
    extends ConsumerState<InstallationDetailsScreen> {
  final ImagePicker _picker = ImagePicker();
  Map<String, dynamic>? _associatedDeal;
  List<Map<String, dynamic>> _customerDeals = [];
  bool _hasExplicitDealTag = false;
  QgNocDocument? _nocDoc;
  bool _loadingNoc = true;
  bool _isPdfActionBusy = false;

  final Map<String, TextEditingController> _installedQtyControllers = {};
  String _loadedItemsSignature = '';
  bool _dirtyInstalledQty = false;
  bool _isSavingInstalledQty = false;
  bool _isProcessingUnlockAction = false;
  bool _adminQtyEditOverride = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAssociatedDealAndNoc();
    });
  }

  @override
  void dispose() {
    for (final c in _installedQtyControllers.values) {
      c.dispose();
    }
    _installedQtyControllers.clear();
    super.dispose();
  }

  num _parseItemNum(dynamic raw, {num fallback = 0}) {
    if (raw is num) return raw;
    return num.tryParse(raw?.toString().trim() ?? '') ?? fallback;
  }

  String _formatItemQty(num val) {
    if (val % 1 == 0) return val.toInt().toString();
    return val.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  num _resolvePersistedInstalledQty(
    Map<String, dynamic> item, {
    required num installQty,
    required bool isClosed,
  }) {
    if (item.containsKey('installed_qty') && item['installed_qty'] != null) {
      return _parseItemNum(item['installed_qty']).clamp(0, installQty);
    }
    return isClosed ? installQty : 0;
  }

  void _syncInstalledQtyControllers(
    Installation installation,
    List<Map<String, dynamic>> items,
    bool isClosed,
  ) {
    final sig = '${installation.id}|${installation.notes ?? ''}|$isClosed';
    if (sig == _loadedItemsSignature || _dirtyInstalledQty) return;

    _loadedItemsSignature = sig;
    final neededKeys = <String>{};
    for (int i = 0; i < items.length; i++) {
      final key = 'item_$i';
      neededKeys.add(key);
      final installQty = _parseItemNum(items[i]['qty'], fallback: 1);
      final installedQty = _resolvePersistedInstalledQty(
        items[i],
        installQty: installQty,
        isClosed: isClosed,
      );
      final formatted = _formatItemQty(installedQty);
      if (_installedQtyControllers.containsKey(key)) {
        if (_installedQtyControllers[key]!.text != formatted) {
          _installedQtyControllers[key]!.text = formatted;
        }
      } else {
        _installedQtyControllers[key] = TextEditingController(text: formatted);
      }
    }
    final obsolete = _installedQtyControllers.keys
        .where((k) => !neededKeys.contains(k))
        .toList();
    for (final k in obsolete) {
      _installedQtyControllers[k]?.dispose();
      _installedQtyControllers.remove(k);
    }
  }

  Map<String, dynamic>? _parseUnlockRequest(Installation installation) {
    final notes = installation.notes ?? '';
    if (notes.isEmpty) return null;
    final match = RegExp(r'\[UNLOCK_REQUEST:(\{.*?\})\]').firstMatch(notes);
    if (match == null) return null;
    try {
      final parsed = jsonDecode(match.group(1)!);
      if (parsed is Map) {
        return Map<String, dynamic>.from(parsed);
      }
    } catch (_) {}
    return null;
  }

  bool _isUnlockApproved(Installation installation) {
    final req = _parseUnlockRequest(installation);
    return req?['status']?.toString() == 'approved';
  }

  String _upsertUnlockRequestTag(String notes, Map<String, dynamic> data) {
    final tag = '[UNLOCK_REQUEST:${jsonEncode(data)}]';
    final regex = RegExp(r'\[UNLOCK_REQUEST:\{.*?\}\]');
    if (regex.hasMatch(notes)) {
      return notes.replaceFirst(regex, tag).trim();
    }
    return notes.trim().isEmpty ? tag : '${notes.trim()}\n$tag';
  }

  bool _areAllItemsZero(
    List<Map<String, dynamic>> items,
    bool isClosed,
  ) {
    if (items.isEmpty) return true;
    for (final it in items) {
      final installQty = _parseItemNum(it['qty'], fallback: 1);
      final installedQty = _resolvePersistedInstalledQty(
        it,
        installQty: installQty,
        isClosed: isClosed,
      );
      if ((installQty - installedQty) > 0.0001) {
        return false;
      }
    }
    return true;
  }

  bool _isStep5Satisfied(
    Installation installation,
    List<Map<String, dynamic>> items,
    bool isClosed,
  ) {
    if (isClosed) return true;
    if (items.isEmpty) return true;
    if (_dirtyInstalledQty) return false;
    return _areAllItemsZero(items, isClosed) || _isUnlockApproved(installation);
  }

  bool _hasSavedPositiveInstalledQty(List<Map<String, dynamic>> items) {
    bool hasSavedKey = false;
    bool hasPositiveQty = false;
    for (final it in items) {
      if (it.containsKey('installed_qty') && it['installed_qty'] != null) {
        hasSavedKey = true;
        final val = _parseItemNum(it['installed_qty'], fallback: 0);
        if (val > 0.0001) {
          hasPositiveQty = true;
        }
      }
    }
    return hasSavedKey && hasPositiveQty;
  }

  Future<void> _requestAdminUnlock(Installation installation) async {
    if (_isProcessingUnlockAction) return;
    final noteCtrl = TextEditingController();
    String? errorText;
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.lock_open_rounded, color: Color(0xFF4F46E5), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Request Partial Completion',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter the reason for partial completion. This reason will be sent to Admins for approval and printed on the Installation Completion PDF.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF475569), height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    autofocus: true,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Partial Completion Reason *',
                      hintText: 'e.g. Remaining 1 NOS GI tee 1inch arranged on site / client approved partial handover',
                      border: const OutlineInputBorder(),
                      errorText: errorText,
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setDialogState(() => errorText = null);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.send_rounded, size: 16),
              label: const Text('Send Request'),
              onPressed: () {
                final txt = noteCtrl.text.trim();
                if (txt.isEmpty) {
                  setDialogState(() => errorText = 'Please enter a reason');
                  return;
                }
                Navigator.pop(ctx, txt);
              },
            ),
          ],
        ),
      ),
    );
    noteCtrl.dispose();
    if (note == null || note.isEmpty || !mounted) return;

    setState(() => _isProcessingUnlockAction = true);
    try {
      final profile = ref.read(currentProfileProvider);
      final reqPayload = <String, dynamic>{
        'status': 'pending',
        'requested_by_id': profile?.id ?? '',
        'requested_by_name': profile?.fullName ?? 'Staff User',
        'requested_at': DateTime.now().toUtc().toIso8601String(),
        if (note.isNotEmpty) 'request_note': note,
      };
      final updatedNotes = _upsertUnlockRequestTag(installation.notes ?? '', reqPayload);
      await ref
          .read(installationsProvider.notifier)
          .updateNotes(installation.id, updatedNotes);

      final supabase = ref.read(supabaseClientProvider);
      final requester = profile?.fullName ?? 'Staff User';
      final noteSuffix = note.isNotEmpty ? ' Note: $note' : '';
      await NotificationBackendHelper.notifyRoles(
        supabase: supabase,
        roles: ['admin', 'super_admin'],
        title: 'Unlock Request: ${installation.ticketNumber}',
        body: '$requester requested admin unlock for ${installation.customerName} (${installation.ticketNumber}) with pending balance qty.$noteSuffix',
        type: 'admin_alert',
        relatedPipelineId: _associatedDeal?['id']?.toString(),
        allowDuplicate: true,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unlock request sent to Admins!'),
            backgroundColor: Color(0xFF4F46E5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to send unlock request: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingUnlockAction = false);
    }
  }

  Future<void> _approveUnlockRequest(
    Installation installation,
    Map<String, dynamic> existingReq,
  ) async {
    if (_isProcessingUnlockAction) return;
    setState(() => _isProcessingUnlockAction = true);
    try {
      final profile = ref.read(currentProfileProvider);
      final adminName = profile?.fullName ?? 'Admin';
      final updatedReq = Map<String, dynamic>.from(existingReq)
        ..['status'] = 'approved'
        ..['reviewed_by_id'] = profile?.id ?? ''
        ..['reviewed_by_name'] = adminName
        ..['reviewed_at'] = DateTime.now().toUtc().toIso8601String()
        ..remove('rejection_reason');

      final updatedNotes = _upsertUnlockRequestTag(installation.notes ?? '', updatedReq);
      await ref
          .read(installationsProvider.notifier)
          .updateNotes(installation.id, updatedNotes);

      final requesterId = existingReq['requested_by_id']?.toString() ?? '';
      if (requesterId.isNotEmpty) {
        await NotificationBackendHelper.notifyUser(
          supabase: ref.read(supabaseClientProvider),
          userId: requesterId,
          title: 'Unlock Approved: ${installation.ticketNumber}',
          body: '$adminName approved unlocking Signatures, NOC & Completion for ${installation.ticketNumber}.',
          type: 'step_unlocked',
          relatedPipelineId: _associatedDeal?['id']?.toString(),
          allowDuplicate: true,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✓ Unlock request approved! Signatures, NOC & Completion are now active.'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to approve request: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingUnlockAction = false);
    }
  }

  Future<void> _rejectUnlockRequest(
    Installation installation,
    Map<String, dynamic> existingReq,
  ) async {
    if (_isProcessingUnlockAction) return;
    final reasonCtrl = TextEditingController();
    String? errorText;
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.cancel_outlined, color: Color(0xFFEF4444), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reject Unlock Request',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter a reason for rejecting this unlock request. The requester will see this reason and can resend after correcting.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF475569), height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtrl,
                    autofocus: true,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Rejection Reason *',
                      hintText: 'e.g. Complete GI tee 1inch installation or update installed qty first',
                      border: const OutlineInputBorder(),
                      errorText: errorText,
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setDialogState(() => errorText = null);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final txt = reasonCtrl.text.trim();
                if (txt.isEmpty) {
                  setDialogState(() => errorText = 'Please enter a rejection reason');
                  return;
                }
                Navigator.pop(ctx, txt);
              },
              child: const Text('Reject Request'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    if (reason == null || !mounted) return;

    setState(() => _isProcessingUnlockAction = true);
    try {
      final profile = ref.read(currentProfileProvider);
      final adminName = profile?.fullName ?? 'Admin';
      final updatedReq = Map<String, dynamic>.from(existingReq)
        ..['status'] = 'rejected'
        ..['reviewed_by_id'] = profile?.id ?? ''
        ..['reviewed_by_name'] = adminName
        ..['reviewed_at'] = DateTime.now().toUtc().toIso8601String()
        ..['rejection_reason'] = reason;

      final updatedNotes = _upsertUnlockRequestTag(installation.notes ?? '', updatedReq);
      await ref
          .read(installationsProvider.notifier)
          .updateNotes(installation.id, updatedNotes);

      final requesterId = existingReq['requested_by_id']?.toString() ?? '';
      if (requesterId.isNotEmpty) {
        await NotificationBackendHelper.notifyUser(
          supabase: ref.read(supabaseClientProvider),
          userId: requesterId,
          title: 'Unlock Rejected: ${installation.ticketNumber}',
          body: '$adminName rejected unlock request for ${installation.ticketNumber}. Reason: $reason',
          type: 'admin_alert',
          relatedPipelineId: _associatedDeal?['id']?.toString(),
          allowDuplicate: true,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unlock request rejected and user notified.'),
            backgroundColor: Color(0xFFEF4444),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reject request: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingUnlockAction = false);
    }
  }

  Widget _buildUnlockRequestPanel({
    required Installation installation,
    required List<Map<String, dynamic>> items,
    required bool isClosed,
    required bool isAdminUser,
  }) {
    if (isClosed || items.isEmpty) return const SizedBox.shrink();
    final bool allZero = _areAllItemsZero(items, isClosed) && !_dirtyInstalledQty;
    final req = _parseUnlockRequest(installation);
    final reqStatus = req?['status']?.toString();

    final bool hasSavedPositive = _hasSavedPositiveInstalledQty(items);

    if (allZero && reqStatus == null) return const SizedBox.shrink();

    if (reqStatus == 'approved') {
      final reviewer = req?['reviewed_by_name']?.toString() ?? 'Admin';
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.verified_user_outlined, size: 18, color: Color(0xFF047857)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Admin Unlock Approved by $reviewer — Taking Signatures, NOC & Completion are unlocked.',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF047857),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (reqStatus == 'pending') {
      final reqBy = req?['requested_by_name']?.toString() ?? 'Staff';
      final reqNote = req?['request_note']?.toString() ?? '';
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isAdminUser ? const Color(0xFFEEF2FF) : const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isAdminUser ? const Color(0xFFC7D2FE) : const Color(0xFFFDE68A),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isAdminUser ? Icons.admin_panel_settings_outlined : Icons.hourglass_top_rounded,
                  size: 18,
                  color: isAdminUser ? const Color(0xFF4338CA) : const Color(0xFFB45309),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAdminUser
                            ? 'Admin Approval Requested by $reqBy'
                            : 'Unlock Request Pending Admin Approval',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: isAdminUser ? const Color(0xFF312E81) : const Color(0xFF92400E),
                        ),
                      ),
                      if (reqNote.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Note: $reqNote',
                          style: TextStyle(
                            fontSize: 12,
                            color: isAdminUser ? const Color(0xFF3730A3) : const Color(0xFF78350F),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (isAdminUser) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _isProcessingUnlockAction
                        ? null
                        : () => _approveUnlockRequest(installation, req!),
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text(
                      'Accept & Unlock',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFFCA5A5)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _isProcessingUnlockAction
                        ? null
                        : () => _rejectUnlockRequest(installation, req!),
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    label: const Text(
                      'Reject with Reason',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    if (reqStatus == 'rejected') {
      final reviewer = req?['reviewed_by_name']?.toString() ?? 'Admin';
      final reason = req?['rejection_reason']?.toString() ?? 'No reason provided';
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final info = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline, size: 18, color: Color(0xFFDC2626)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Unlock Request Rejected by $reviewer',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Reason: $reason',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF7F1D1D),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final resendBtn = (!isAdminUser &&
                    !allZero &&
                    !_dirtyInstalledQty &&
                    hasSavedPositive)
                ? ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _isProcessingUnlockAction
                        ? null
                        : () => _requestAdminUnlock(installation),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text(
                      'Resend Request',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  )
                : null;

            if (constraints.maxWidth < 500) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  info,
                  if (resendBtn != null) ...[
                    const SizedBox(height: 10),
                    resendBtn,
                  ],
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: info),
                if (resendBtn != null) ...[
                  const SizedBox(width: 10),
                  resendBtn,
                ],
              ],
            );
          },
        ),
      );
    }

    if (!isAdminUser && !allZero && !_dirtyInstalledQty && hasSavedPositive) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4F46E5),
              side: const BorderSide(color: Color(0xFFC7D2FE)),
              backgroundColor: const Color(0xFFEEF2FF),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _isProcessingUnlockAction
                ? null
                : () => _requestAdminUnlock(installation),
            icon: const Icon(Icons.lock_open_rounded, size: 17),
            label: const Text(
              'Request Partial Completion to Admin',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Future<void> _saveInstalledQuantities(
    Installation installation,
    List<Map<String, dynamic>> items,
  ) async {
    if (_isSavingInstalledQty || items.isEmpty) return;
    final profile = ref.read(currentProfileProvider);
    final isAdminUser = (profile?.primaryRole.isAdminEquivalent == true) ||
        (profile?.roles.any((r) => r.isAdminEquivalent) == true);
    final reqStatus = _parseUnlockRequest(installation)?['status']?.toString();
    final bool canOverride = _adminQtyEditOverride && isAdminUser;
    if (!canOverride &&
        (reqStatus == 'approved' || (reqStatus == 'pending' && !isAdminUser))) {
      return;
    }
    setState(() => _isSavingInstalledQty = true);

    try {
      final List<Map<String, dynamic>> updatedItems = [];
      bool allBalanced = true;
      for (int i = 0; i < items.length; i++) {
        final copy = Map<String, dynamic>.from(items[i]);
        final installQty = _parseItemNum(copy['qty'], fallback: 1);
        final ctrl = _installedQtyControllers['item_$i'];
        final entered = _parseItemNum(ctrl?.text, fallback: 0);
        final clamped = entered.clamp(0, installQty);

        if ((installQty - clamped) > 0.0001) {
          allBalanced = false;
        }

        copy['qty'] = installQty % 1 == 0 ? installQty.toInt() : installQty;
        copy['installed_qty'] = clamped % 1 == 0 ? clamped.toInt() : clamped;
        updatedItems.add(copy);

        if (ctrl != null) {
          final formatted = _formatItemQty(clamped);
          if (ctrl.text != formatted) ctrl.text = formatted;
        }
      }

      String currentNotes = installation.notes ?? '';
      final newTag = '[INSTALLED_ITEMS:${jsonEncode(updatedItems)}]';
      final humanItems = updatedItems.map((e) {
        final uomStr = (e['uom'] != null && e['uom'].toString().isNotEmpty)
            ? ' ${e['uom']}'
            : '';
        final desc = (e['description'] ?? e['name'] ?? 'Item').toString().trim();
        return '$desc (Qty: ${_formatItemQty(_parseItemNum(e['qty'], fallback: 1))}$uomStr)';
      }).join(', ');
      final newHumanLine = 'Installed Items: $humanItems';

      final tagRegex = RegExp(r'\[INSTALLED_ITEMS:\s*\[.*?\]\s*\]', dotAll: true);
      if (tagRegex.hasMatch(currentNotes)) {
        currentNotes = currentNotes.replaceFirst(tagRegex, newTag);
      } else {
        currentNotes = currentNotes.trim().isEmpty
            ? newTag
            : '${currentNotes.trim()}\n$newTag';
      }

      final humanRegex = RegExp(r'Installed Items:\s*[^\n]+');
      if (humanRegex.hasMatch(currentNotes)) {
        currentNotes = currentNotes.replaceFirst(humanRegex, newHumanLine);
      } else {
        currentNotes = '$newHumanLine\n$currentNotes';
      }

      await ref
          .read(installationsProvider.notifier)
          .updateNotes(installation.id, currentNotes.trim());

      if (mounted) {
        setState(() {
          _dirtyInstalledQty = false;
          _adminQtyEditOverride = false;
          _loadedItemsSignature = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              allBalanced
                  ? '✓ All quantities saved (Balance Qty = 0). Signatures, Completion & NOC unlocked!'
                  : 'Installed quantities saved. Set all items to Balance Qty = 0 to unlock signatures, completion & NOC.',
            ),
            backgroundColor:
                allBalanced ? const Color(0xFF10B981) : const Color(0xFF0284C7),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save installed quantities: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingInstalledQty = false);
    }
  }

  Future<void> _selectDealForInstallation(Installation installation) async {
    if (_customerDeals.isEmpty) return;
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Select Deal for NOC & Verification',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int idx = 0; idx < _customerDeals.length; idx++)
                  Builder(builder: (_) {
                    final d = _customerDeals[idx];
                    final isSelected = _associatedDeal?['id'] == d['id'];
                    final dNum = d['deal_id']?.toString().trim() ?? 'Deal';
                    final prod = (d['products'] is Map)
                        ? (d['products']['name']?.toString() ?? 'System')
                        : 'System';
                    return Padding(
                      padding: EdgeInsets.only(bottom: idx == _customerDeals.length - 1 ? 0 : 8),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        tileColor: isSelected
                            ? const Color(0xFFEEF2FF)
                            : const Color(0xFFF8FAFC),
                        title: Text(
                          '$dNum • $prod',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(Icons.check_circle, color: Color(0xFF4F46E5))
                            : null,
                        onTap: () => Navigator.pop(ctx, d),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;

    final pickedId = picked['id']?.toString() ?? '';
    final pickedNum = picked['deal_id']?.toString().trim() ?? '';
    final dealLine = pickedNum.isNotEmpty
        ? 'Deal ID: $pickedNum ($pickedId)'
        : 'Deal ID: $pickedId';

    String currentNotes = installation.notes ?? '';
    final dealRegex = RegExp(r'Deal ID:\s*[^\n]+');
    if (dealRegex.hasMatch(currentNotes)) {
      currentNotes = currentNotes.replaceFirst(dealRegex, dealLine);
    } else {
      currentNotes = currentNotes.trim().isEmpty
          ? dealLine
          : '$dealLine\n${currentNotes.trim()}';
    }

    try {
      await ref
          .read(installationsProvider.notifier)
          .updateNotes(installation.id, currentNotes.trim());
      await _loadAssociatedDealAndNoc();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to link deal: $e')),
        );
      }
    }
  }

  Widget _buildImage(String url,
      {double? height, double? width, BoxFit fit = BoxFit.cover}) {
    if (url.startsWith('data:image')) {
      final base64Str = url.split(',').last;
      return Image.memory(
        base64Decode(base64Str),
        height: height,
        width: width,
        fit: fit,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, size: 40),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      height: height,
      width: width,
      fit: fit,
      placeholder: (context, url) =>
          const Center(child: CircularProgressIndicator()),
      errorWidget: (context, url, error) =>
          const Icon(Icons.broken_image, size: 40),
    );
  }

  void _showImagePreview(BuildContext context, String url) {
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
                    child: _buildImage(url, fit: BoxFit.contain),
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
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white, size: 24),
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

  void _confirmDeleteInstallation(Installation installation) {
    final profile = ref.read(currentProfileProvider);
    final isManagerOnly = (profile?.roles.contains(UserRole.manager) ?? false) &&
        !((profile?.roles.any((r) => r.isAdminEquivalent) == true) ?? false);
    final isAdminOnly = !isManagerOnly &&
        ((profile?.primaryRole.isAdminEquivalent == true) ||
            ((profile?.roles.any((r) => r.isAdminEquivalent) == true) ?? false));
    if (!isAdminOnly) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Installation'),
        content: Text(
            'Are you sure you want to delete installation ${installation.ticketNumber}? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(ctx);
              await ref
                  .read(installationsProvider.notifier)
                  .deleteInstallation(installation.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Installation deleted successfully'),
                    backgroundColor: AppColors.error,
                  ),
                );
                context.pop();
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndUploadPhoto(
      Installation installation, bool isAfterPhoto) async {
    try {
      final XFile? photo =
          await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
      if (photo == null) return;

      final bytes = await photo.readAsBytes();
      final base64Str = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      final supabase = ref.read(supabaseClientProvider);
      final uploadedUrl = await StorageService.uploadImage(
        supabase: supabase,
        base64OrPath: base64Str,
        folder: 'installation_photos',
      );

      if (uploadedUrl != null) {
        if (isAfterPhoto) {
          await ref
              .read(installationsProvider.notifier)
              .updateAfterPhoto(installation.id, uploadedUrl);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Photo uploaded successfully!'),
              backgroundColor: Color(0xFF10B981),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error uploading photo: $e')),
        );
      }
    }
  }

  Future<void> _takeTechnicianSignature(Installation installation) async {
    final isClosed = installation.status == 'closed' ||
        installation.status == 'resolved' ||
        installation.status == 'completed';
    final items = _resolveInstalledItems(installation);
    if (!_isStep5Satisfied(installation, items, isClosed)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Signatures locked: Save Installed Qty until all Balance Qty = 0 first.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final signatureData = await showDialog<String>(
      context: context,
      builder: (ctx) => const SignaturePadDialog(title: 'Technician Digital Signature'),
    );

    if (signatureData != null && signatureData.isNotEmpty) {
      try {
        final supabase = ref.read(supabaseClientProvider);
        final publicUrl = await StorageService.uploadImage(
          supabase: supabase,
          base64OrPath: signatureData,
          folder: 'signatures',
        );

        if (publicUrl != null) {
          await ref.read(installationsProvider.notifier).saveTechnicianSignature(installation.id, publicUrl);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Technician signature saved successfully!'), backgroundColor: Color(0xFF10B981)),
            );
          }
        } else {
          throw Exception('Failed to upload technician signature');
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error saving signature: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _takeCustomerSignature(Installation installation) async {
    final isClosed = installation.status == 'closed' ||
        installation.status == 'resolved' ||
        installation.status == 'completed';
    final items = _resolveInstalledItems(installation);
    if (!_isStep5Satisfied(installation, items, isClosed)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Signatures locked: Save Installed Qty until all Balance Qty = 0 first.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final signatureData = await showDialog<String>(
      context: context,
      builder: (ctx) => const SignaturePadDialog(title: 'Customer Digital Signature'),
    );

    if (signatureData != null && signatureData.isNotEmpty) {
      try {
        final supabase = ref.read(supabaseClientProvider);
        final publicUrl = await StorageService.uploadImage(
          supabase: supabase,
          base64OrPath: signatureData,
          folder: 'signatures',
        );

        if (publicUrl != null) {
          await ref.read(installationsProvider.notifier).saveCustomerSignature(installation.id, publicUrl);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Customer signature saved successfully!'), backgroundColor: Color(0xFF10B981)),
            );
          }
        } else {
          throw Exception('Failed to upload customer signature');
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error saving signature: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _editSealNumberAfter(Installation installation) async {
    final controller = TextEditingController(text: installation.sealNumberAfter ?? '');
    final seal = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Post-Installation Seal Number', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.bold, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the new seal number placed after installation completion:',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Seal Number (After)',
                hintText: 'e.g. SL-984210',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.security_outlined),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
            child: const Text('Save Seal', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (seal != null && seal.isNotEmpty) {
      await ref.read(installationsProvider.notifier).updateSealNumberAfter(installation.id, seal);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Post-installation seal number saved!'), backgroundColor: Color(0xFF10B981)),
        );
      }
    }
  }

  void _markAsCompleted(Installation installation) async {
    final isClosed = installation.status == 'closed' ||
        installation.status == 'resolved' ||
        installation.status == 'completed';
    final items = _resolveInstalledItems(installation);
    final bool step5Satisfied = _isStep5Satisfied(installation, items, isClosed);

    final List<String> missing = [];
    if (!step5Satisfied) {
      missing.add(_dirtyInstalledQty
          ? 'Save Installed Quantities (unsaved edits)'
          : 'All Installed Items must have Balance Qty = 0');
    }
    if (installation.technicianSignatureUrl == null || installation.technicianSignatureUrl!.isEmpty) {
      missing.add('Technician Signature');
    }
    if (installation.customerSignatureUrl == null || installation.customerSignatureUrl!.isEmpty) {
      missing.add('Customer Signature');
    }
    if (installation.afterImageUrl == null || installation.afterImageUrl!.isEmpty) {
      missing.add('After-Installation Photo');
    }
    if (installation.sealNumberAfter == null || installation.sealNumberAfter!.trim().isEmpty) {
      missing.add('Seal Number (After)');
    }

    if (missing.isNotEmpty) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: const [
              Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 26),
              SizedBox(width: 8),
              Expanded(
                child: Text('Required Steps Missing',
                    style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.bold, fontSize: 16)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Please complete the following mandatory items before confirming installation completion:',
                style: TextStyle(fontFamily: 'Inter', fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 14),
              ...missing.map(
                (item) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close, color: Color(0xFFEF4444), size: 14),
                      ),
                      const SizedBox(width: 10),
                      Text(item,
                          style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Use the action buttons below on this screen to take signatures, upload photos, and record the seal number.',
                style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Understood', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Confirm Installation Completion', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.bold)),
        content: const Text(
            'All verification requirements (Technician signature, Customer signature, After photo, Seal number) have been verified.\n\nAre you sure you want to confirm and mark this installation as completed?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                const Text('Confirm & Complete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ref
          .read(installationsProvider.notifier)
          .completeInstallation(installation.id);
      final dealId = _associatedDeal?['id']?.toString();
      if (dealId != null && dealId.isNotEmpty) {
        try {
          await ref
              .read(supabaseClientProvider)
              .from('sales_pipelines')
              .update({'updated_at': DateTime.now().toUtc().toIso8601String()})
              .eq('id', dealId);
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✓ Installation marked as completed!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final installations = ref.watch(installationsProvider);
    final installation = installations.firstWhere(
      (c) => c.id == widget.installationId,
      orElse: () => Installation(
        id: '',
        ticketNumber: '',
        customerId: '',
        customerName: 'Not Found',
        customerPhone: '',
        customerAddress: '',
        priority: 'Low',
        title: 'Installation Not Found',
        description: '',
        tatRemaining: '',
        createdAt: DateTime.now(),
      ),
    );

    if (installation.id.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Not Found')),
        body: const Center(child: Text('Installation ticket not found.')),
      );
    }

    final profile = ref.watch(currentProfileProvider);
    final isManagerOnly = (profile?.roles.contains(UserRole.manager) ?? false) &&
        !((profile?.roles.any((r) => r.isAdminEquivalent) == true) ?? false);
    final isAdminOrCoordinator = !isManagerOnly &&
        ((profile?.primaryRole.isAdminEquivalent == true) ||
            profile?.primaryRole == UserRole.serviceHead ||
            (profile?.roles.any((r) => r.isAdminEquivalent) == true));
    final isAdminOnly = !isManagerOnly &&
        ((profile?.primaryRole.isAdminEquivalent == true) ||
            (profile?.roles.any((r) => r.isAdminEquivalent) == true));
    final isClosed =
        installation.status == 'closed' || installation.status == 'resolved';

    Color statusColor;
    String statusText;
    switch (installation.status) {
      case 'pending':
        statusColor = const Color(0xFFEF4444);
        statusText = 'PENDING';
        break;
      case 'assigned':
      case 'in_progress':
        statusColor = const Color(0xFF3B82F6);
        statusText = 'IN PROGRESS';
        break;
      case 'closed':
      case 'resolved':
        statusColor = const Color(0xFF10B981);
        statusText = 'COMPLETED';
        break;
      default:
        statusColor = Colors.grey;
        statusText = installation.status.toUpperCase();
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          installation.ticketNumber,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.bold,
              color: Colors.white),
        ),
        backgroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          if (isAdminOnly)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.white),
              tooltip: 'Delete Installation (Admin Only)',
              onPressed: () => _confirmDeleteInstallation(installation),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status & Priority Banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('STATUS',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusText,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: statusColor),
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('PRIORITY',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Text(
                        installation.priority,
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.bold,
                            fontSize: 13),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Customer Details Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Customer Information',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.business_outlined,
                            size: 18, color: Color(0xFF0284C7)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            installation.customerName,
                            style: const TextStyle(
                                fontFamily: 'Inter',
                                fontWeight: FontWeight.bold,
                                fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                    if (installation.customerPhone.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.phone_outlined,
                              size: 18, color: Color(0xFF0284C7)),
                          const SizedBox(width: 8),
                          Text(installation.customerPhone,
                              style: const TextStyle(fontSize: 13)),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.call,
                                color: Color(0xFF10B981), size: 20),
                            onPressed: () => launchUrl(
                                Uri.parse('tel:${installation.customerPhone}')),
                          ),
                        ],
                      ),
                    ],
                    if (installation.customerAddress.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.location_on_outlined,
                              size: 18, color: Color(0xFF0284C7)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              installation.customerAddress,
                              style: TextStyle(
                                  fontSize: 13, color: Colors.grey.shade700),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Installation Work Scope Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Work Scope & Technical Details',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      installation.title,
                      style: const TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w600,
                          fontSize: 14),
                    ),
                    if (installation.description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        installation.description,
                        style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade700,
                            height: 1.4),
                      ),
                    ],
                    if (installation.sealNumberBefore != null &&
                        installation.sealNumberBefore!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(Icons.security_outlined,
                              size: 16, color: Color(0xFF0284C7)),
                          const SizedBox(width: 6),
                          Text(
                            'Seal #: ${installation.sealNumberBefore}',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Installed Items Card (from Delivery Challan)
            Builder(builder: (context) {
              final items = _resolveInstalledItems(installation);
              if (items.isEmpty) return const SizedBox.shrink();
              _syncInstalledQtyControllers(installation, items, isClosed);
              final reqStatus = _parseUnlockRequest(installation)?['status']?.toString();
              final bool lockedByPartialRequest =
                  reqStatus == 'approved' || (reqStatus == 'pending' && !isAdminOnly);
              final bool isBaseEditingEnabled =
                  !isClosed && !isManagerOnly && !lockedByPartialRequest;
              final bool canEditQty =
                  isBaseEditingEnabled || (isAdminOnly && _adminQtyEditOverride);
              final bool step5Done = _isStep5Satisfied(installation, items, isClosed);

              num totalLiveBalance = 0;
              for (int i = 0; i < items.length; i++) {
                final installQty = _parseItemNum(items[i]['qty'], fallback: 1);
                final ctrl = _installedQtyControllers['item_$i'];
                final entered = _parseItemNum(ctrl?.text, fallback: 0).clamp(0, installQty);
                totalLiveBalance += (installQty - entered).clamp(0, installQty);
              }
              final bool allLiveZero = totalLiveBalance <= 0.0001;

              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: step5Done
                          ? const Color(0xFFBBF7D0)
                          : const Color(0xFFFDE68A),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final titleRow = Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                Icon(Icons.local_shipping_outlined, size: 18, color: Color(0xFF0284C7)),
                                SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Installed Items (Delivery Challan)',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                              ],
                            );
                            final chips = Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE0F2FE),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${items.length} items',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0369A1)),
                                  ),
                                ),
                                if (isAdminOnly && !isBaseEditingEnabled)
                                  TextButton.icon(
                                    onPressed: _isSavingInstalledQty
                                        ? null
                                        : () {
                                            setState(() {
                                              if (_adminQtyEditOverride) {
                                                _adminQtyEditOverride = false;
                                                _dirtyInstalledQty = false;
                                                _loadedItemsSignature = '';
                                              } else {
                                                _adminQtyEditOverride = true;
                                              }
                                            });
                                          },
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      minimumSize: const Size(0, 28),
                                      backgroundColor: _adminQtyEditOverride
                                          ? const Color(0xFFFEF2F2)
                                          : const Color(0xFFEEF2FF),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    icon: Icon(
                                      _adminQtyEditOverride ? Icons.close : Icons.edit_outlined,
                                      size: 14,
                                      color: _adminQtyEditOverride
                                          ? const Color(0xFFDC2626)
                                          : const Color(0xFF4338CA),
                                    ),
                                    label: Text(
                                      _adminQtyEditOverride ? 'Cancel Edit' : 'Edit Qty',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: _adminQtyEditOverride
                                            ? const Color(0xFFDC2626)
                                            : const Color(0xFF4338CA),
                                      ),
                                    ),
                                  ),
                                if (canEditQty && !allLiveZero)
                                  TextButton.icon(
                                    onPressed: _isSavingInstalledQty
                                        ? null
                                        : () {
                                            setState(() {
                                              for (int i = 0; i < items.length; i++) {
                                                final q = _parseItemNum(items[i]['qty'], fallback: 1);
                                                _installedQtyControllers['item_$i']?.text = _formatItemQty(q);
                                              }
                                              _dirtyInstalledQty = true;
                                            });
                                          },
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      minimumSize: const Size(0, 28),
                                      backgroundColor: const Color(0xFFEFF6FF),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    icon: const Icon(Icons.done_all, size: 14, color: Color(0xFF1D4ED8)),
                                    label: const Text(
                                      'Fill Full Qty',
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF1D4ED8)),
                                    ),
                                  ),
                              ],
                            );
                            if (constraints.maxWidth < 480) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  titleRow,
                                  const SizedBox(height: 8),
                                  chips,
                                ],
                              );
                            }
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(child: titleRow),
                                const SizedBox(width: 8),
                                chips,
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        for (int i = 0; i < items.length; i++)
                          Builder(builder: (context) {
                            final it = items[i];
                            final desc = (it['description'] ?? it['name'] ?? 'Item').toString();
                            final installQty = _parseItemNum(it['qty'], fallback: 1);
                            final installQtyStr = _formatItemQty(installQty);
                            final uom = (it['uom'] ?? 'NOS').toString();
                            final remark = it['remark']?.toString();
                            final ctrl = _installedQtyControllers['item_$i']!;
                            final enteredRaw = _parseItemNum(ctrl.text, fallback: 0);
                            final installedQty = enteredRaw.clamp(0, installQty);
                            final balanceQty = (installQty - installedQty).clamp(0, installQty);
                            final isBalanced = balanceQty <= 0.0001;
                            final isIntegerQty = installQty % 1 == 0;

                            Widget readOnlyMetricBox({
                              required String label,
                              required String valueText,
                              required Color bgColor,
                              required Color borderColor,
                              required Color textColor,
                            }) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: textColor.withValues(alpha: 0.85),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      valueText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: textColor,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }

                            Widget installedInputBox() {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: canEditQty
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Installed Qty ($uom)',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF334155),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (canEditQty)
                                          InkWell(
                                            borderRadius: BorderRadius.circular(6),
                                            onTap: installedQty > 0
                                                ? () {
                                                    final step = isIntegerQty ? 1 : 0.5;
                                                    final next = (installedQty - step).clamp(0, installQty);
                                                    setState(() {
                                                      ctrl.text = _formatItemQty(next);
                                                      _dirtyInstalledQty = true;
                                                    });
                                                  }
                                                : null,
                                            child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: Icon(
                                                Icons.remove_circle_outline,
                                                size: 18,
                                                color: installedQty > 0
                                                    ? const Color(0xFF0F172A)
                                                    : Colors.grey.shade400,
                                              ),
                                            ),
                                          ),
                                        Expanded(
                                          child: TextField(
                                            controller: ctrl,
                                            enabled: canEditQty,
                                            keyboardType: TextInputType.numberWithOptions(
                                              decimal: !isIntegerQty,
                                            ),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF0F172A),
                                            ),
                                            decoration: const InputDecoration(
                                              isDense: true,
                                              border: InputBorder.none,
                                              contentPadding: EdgeInsets.symmetric(vertical: 4),
                                            ),
                                            onChanged: (val) {
                                              final parsed = num.tryParse(val.trim());
                                              if (parsed != null && parsed > installQty) {
                                                ctrl.text = installQtyStr;
                                                ctrl.selection = TextSelection.collapsed(
                                                  offset: ctrl.text.length,
                                                );
                                              } else if (parsed != null && parsed < 0) {
                                                ctrl.text = '0';
                                                ctrl.selection = const TextSelection.collapsed(offset: 1);
                                              }
                                              setState(() => _dirtyInstalledQty = true);
                                            },
                                          ),
                                        ),
                                        if (canEditQty)
                                          InkWell(
                                            borderRadius: BorderRadius.circular(6),
                                            onTap: installedQty < installQty
                                                ? () {
                                                    final step = isIntegerQty ? 1 : 0.5;
                                                    final next = (installedQty + step).clamp(0, installQty);
                                                    setState(() {
                                                      ctrl.text = _formatItemQty(next);
                                                      _dirtyInstalledQty = true;
                                                    });
                                                  }
                                                : null,
                                            child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: Icon(
                                                Icons.add_circle_outline,
                                                size: 18,
                                                color: installedQty < installQty
                                                    ? const Color(0xFF0284C7)
                                                    : Colors.grey.shade400,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }

                            final installBox = readOnlyMetricBox(
                              label: 'Installation Qty',
                              valueText: '$installQtyStr $uom',
                              bgColor: const Color(0xFFF1F5F9),
                              borderColor: const Color(0xFFE2E8F0),
                              textColor: const Color(0xFF334155),
                            );

                            final balanceBox = readOnlyMetricBox(
                              label: 'Balance Qty',
                              valueText: '${_formatItemQty(balanceQty)} $uom',
                              bgColor: isBalanced
                                  ? const Color(0xFFECFDF5)
                                  : const Color(0xFFFFFBEB),
                              borderColor: isBalanced
                                  ? const Color(0xFFA7F3D0)
                                  : const Color(0xFFFDE68A),
                              textColor: isBalanced
                                  ? const Color(0xFF047857)
                                  : const Color(0xFFB45309),
                            );

                            final Widget installedDisplayBox = canEditQty
                                ? installedInputBox()
                                : readOnlyMetricBox(
                                    label: 'Installed Qty',
                                    valueText: '${_formatItemQty(installedQty)} $uom',
                                    bgColor: const Color(0xFFF1F5F9),
                                    borderColor: const Color(0xFFE2E8F0),
                                    textColor: const Color(0xFF0F172A),
                                  );

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isBalanced
                                      ? const Color(0xFFA7F3D0)
                                      : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final isWide = constraints.maxWidth >= 620;
                                  final titleSection = Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            isBalanced
                                                ? Icons.check_circle
                                                : Icons.pending_actions_outlined,
                                            size: 16,
                                            color: isBalanced
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFFD97706),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              desc,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5,
                                                color: Color(0xFF1E293B),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (remark != null && remark.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          'Remark / S/N: $remark',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontStyle: FontStyle.italic,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ],
                                  );

                                  if (isWide) {
                                    return IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            flex: 4,
                                            child: Align(
                                              alignment: Alignment.centerLeft,
                                              child: titleSection,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          SizedBox(width: 125, child: installBox),
                                          const SizedBox(width: 10),
                                          SizedBox(
                                            width: canEditQty ? 155 : 125,
                                            child: installedDisplayBox,
                                          ),
                                          const SizedBox(width: 10),
                                          SizedBox(width: 125, child: balanceBox),
                                        ],
                                      ),
                                    );
                                  }

                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      titleSection,
                                      const SizedBox(height: 10),
                                      IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            Expanded(child: installBox),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              flex: canEditQty ? 2 : 1,
                                              child: installedDisplayBox,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(child: balanceBox),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            );
                          }),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: step5Done
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: step5Done
                                  ? const Color(0xFFA7F3D0)
                                  : const Color(0xFFFDE68A),
                            ),
                          ),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final statusRow = Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    step5Done ? Icons.verified_outlined : Icons.lock_outline,
                                    size: 18,
                                    color: step5Done
                                        ? const Color(0xFF047857)
                                        : const Color(0xFFB45309),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _dirtyInstalledQty
                                          ? 'Unsaved quantity changes — tap Save to update Balance Qty.'
                                          : (step5Done
                                              ? (_isUnlockApproved(installation) && !_areAllItemsZero(items, isClosed)
                                                  ? 'Admin unlock approved. Signatures, NOC & Completion unlocked.'
                                                  : 'All items balanced (Balance Qty = 0). Signatures, Completion & NOC unlocked.')
                                              : 'Signatures, Completion & NOC are locked until all Balance Qty = 0 (or Admin approves an unlock request).'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: step5Done
                                            ? const Color(0xFF047857)
                                            : const Color(0xFF92400E),
                                      ),
                                    ),
                                  ),
                                ],
                              );

                              final saveBtn = canEditQty
                                  ? ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: _dirtyInstalledQty
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFF0284C7),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                      ),
                                      onPressed: _isSavingInstalledQty
                                          ? null
                                          : () => _saveInstalledQuantities(installation, items),
                                      icon: _isSavingInstalledQty
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(Icons.save_outlined, size: 16),
                                      label: Text(
                                        _isSavingInstalledQty
                                            ? 'Saving...'
                                            : 'Save Installed Qty',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    )
                                  : null;

                              if (constraints.maxWidth < 500) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    statusRow,
                                    if (saveBtn != null) ...[
                                      const SizedBox(height: 10),
                                      saveBtn,
                                    ],
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: statusRow),
                                  if (saveBtn != null) ...[
                                    const SizedBox(width: 12),
                                    saveBtn,
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                        _buildUnlockRequestPanel(
                          installation: installation,
                          items: items,
                          isClosed: isClosed,
                          isAdminUser: isAdminOnly,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

            // Technician Assigned Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Assigned Installer',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (isAdminOrCoordinator && !isClosed)
                          TextButton(
                            onPressed: () => context.push('/installations/assign'),
                            child: const Text('Reassign'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor:
                              const Color(0xFF0284C7).withValues(alpha: 0.15),
                          child: const Icon(Icons.engineering,
                              color: Color(0xFF0284C7)),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              installation.technicianName ?? 'Unassigned',
                              style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14),
                            ),
                            Text(
                              'TAT Remaining: ${installation.tatRemaining}',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Photos Section (Before & After)
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Site Photos & Proof of Work',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (!isClosed)
                          IconButton(
                            icon: const Icon(Icons.add_a_photo_outlined,
                                color: Color(0xFF0284C7)),
                            tooltip: 'Add Completion Photo',
                            onPressed: () =>
                                _pickAndUploadPhoto(installation, true),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (installation.beforeImageUrl != null &&
                        installation.beforeImageUrl!.isNotEmpty) ...[
                      const Text('Pre-Installation Photos:',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textSecondary)),
                      const SizedBox(height: 8),
                      _buildPhotoRow(installation.beforeImageUrl!),
                      const SizedBox(height: 14),
                    ],
                    if (installation.afterImageUrl != null &&
                        installation.afterImageUrl!.isNotEmpty) ...[
                      const Text('Post-Installation Photos:',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textSecondary)),
                      const SizedBox(height: 8),
                      _buildPhotoRow(installation.afterImageUrl!),
                    ] else ...[
                      Text(
                        'No completion photos uploaded yet.',
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade500,
                            fontStyle: FontStyle.italic),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Sign-off & Post-Installation Verification Card
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isClosed
                      ? Colors.grey.shade200
                      : const Color(0xFF0284C7).withValues(alpha: 0.35),
                  width: isClosed ? 1 : 1.5,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.verified_user_outlined,
                                  size: 18, color: Color(0xFF0284C7)),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Sign-off & Verification',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                        if (!isClosed)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'REQUIRED FOR CLOSURE',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // 1. Post-Installation Seal Number
                    _buildVerificationRow(
                      icon: Icons.security_outlined,
                      title: 'Seal Number (After)',
                      subtitle: (installation.sealNumberAfter != null &&
                              installation.sealNumberAfter!.trim().isNotEmpty)
                          ? 'Seal #: ${installation.sealNumberAfter}'
                          : 'Not recorded yet',
                      isCompleted: installation.sealNumberAfter != null &&
                          installation.sealNumberAfter!.trim().isNotEmpty,
                      actionLabel: (installation.sealNumberAfter != null &&
                              installation.sealNumberAfter!.trim().isNotEmpty)
                          ? 'Edit Seal #'
                          : 'Enter Seal # (After)',
                      onAction: (!isClosed && !isManagerOnly)
                          ? () => _editSealNumberAfter(installation)
                          : null,
                    ),
                    const Divider(height: 18),

                    // 2. Post-Installation Photos
                    _buildVerificationRow(
                      icon: Icons.add_a_photo_outlined,
                      title: 'After-Installation Photo',
                      subtitle: (installation.afterImageUrl != null &&
                              installation.afterImageUrl!.isNotEmpty)
                          ? '${installation.afterImageUrl!.split('|||').where((u) => u.trim().isNotEmpty).length} photo(s) attached'
                          : 'Mandatory proof of completed site work',
                      isCompleted: installation.afterImageUrl != null &&
                          installation.afterImageUrl!.isNotEmpty,
                      actionLabel: (installation.afterImageUrl != null &&
                              installation.afterImageUrl!.isNotEmpty)
                          ? 'Upload More'
                          : 'Upload After Photo',
                      onAction: (!isClosed && !isManagerOnly)
                          ? () => _pickAndUploadPhoto(installation, true)
                          : null,
                    ),
                    const Divider(height: 18),

                    // 3 & 4. Signatures (locked until all Installed Items have Balance Qty = 0)
                    Builder(builder: (context) {
                      final items = _resolveInstalledItems(installation);
                      final step5Done = _isStep5Satisfied(installation, items, isClosed);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!isClosed && !step5Done) ...[
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.lock_outline, size: 16, color: Color(0xFFB45309)),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Taking signatures is locked until all Installed Items reach Balance Qty = 0 and are saved.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: Color(0xFF92400E),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          _buildSignatureVerificationRow(
                            context: context,
                            title: 'Technician Signature',
                            signatureUrl: installation.technicianSignatureUrl,
                            isClosed: isClosed || isManagerOnly,
                            isLocked: !step5Done,
                            onTakeSignature: () =>
                                _takeTechnicianSignature(installation),
                          ),
                          const Divider(height: 18),
                          _buildSignatureVerificationRow(
                            context: context,
                            title: 'Customer Signature',
                            signatureUrl: installation.customerSignatureUrl,
                            isClosed: isClosed || isManagerOnly,
                            isLocked: !step5Done,
                            onTakeSignature: () =>
                                _takeCustomerSignature(installation),
                          ),
                        ],
                      );
                    }),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Installation Completion Report PDF Section
            if (isClosed ||
                installation.status == 'resolved' ||
                (installation.customerSignatureUrl != null &&
                    installation.technicianSignatureUrl != null)) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.verified, color: Color(0xFF10B981)),
                        SizedBox(width: 8),
                        Text(
                          'Installation Completion Report',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Official report generated with technician and customer verification signatures.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.picture_as_pdf,
                                color: Colors.white, size: 18),
                            label: const Text('View PDF',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold)),
                            onPressed: _isPdfActionBusy
                                ? null
                                : () => _viewInstallationPdf(installation),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.share,
                                color: Colors.white, size: 18),
                            label: const Text('Share PDF',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold)),
                            onPressed: _isPdfActionBusy
                                ? null
                                : () => _shareInstallationPdf(installation),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // ─── NO OBJECTION CERTIFICATE (NOC) ───────────────────────────
            _buildNocSection(installation),
            const SizedBox(height: 20),

            // Complete Action Button
            if (!isClosed)
              Builder(builder: (context) {
                final items = _resolveInstalledItems(installation);
                final bool step5Done = _isStep5Satisfied(installation, items, isClosed);
                final bool canComplete = step5Done && !isManagerOnly;
                return SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: canComplete
                          ? const Color(0xFF10B981)
                          : Colors.grey.shade400,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: Icon(
                      canComplete ? Icons.check_circle_outline : Icons.lock_outline,
                      color: Colors.white,
                    ),
                    label: Text(
                      canComplete
                          ? 'Mark Installation Completed'
                          : 'Locked: Complete Installed Qty (Balance = 0)',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    onPressed: canComplete
                        ? () => _markAsCompleted(installation)
                        : null,
                  ),
                );
              }),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildVerificationRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isCompleted,
    required String actionLabel,
    VoidCallback? onAction,
  }) {
    return Row(
      children: [
        Icon(icon, size: 20, color: const Color(0xFF0284C7)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (isCompleted)
                    const Icon(Icons.check_circle, size: 14, color: Color(0xFF10B981))
                  else
                    const Icon(Icons.error_outline, size: 14, color: Color(0xFFF59E0B)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: isCompleted ? Colors.grey.shade700 : const Color(0xFFD97706),
                ),
              ),
            ],
          ),
        ),
        if (onAction != null)
          OutlinedButton(
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 32),
              side: BorderSide(
                color: isCompleted ? Colors.grey.shade400 : const Color(0xFF0284C7),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              actionLabel,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isCompleted ? const Color(0xFF0F172A) : const Color(0xFF0284C7),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSignatureVerificationRow({
    required BuildContext context,
    required String title,
    required String? signatureUrl,
    required bool isClosed,
    bool isLocked = false,
    required VoidCallback onTakeSignature,
  }) {
    final hasSignature = signatureUrl != null && signatureUrl.isNotEmpty;
    return Row(
      children: [
        const Icon(Icons.draw_outlined, size: 20, color: Color(0xFF0284C7)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (hasSignature)
                    const Icon(Icons.check_circle, size: 14, color: Color(0xFF10B981))
                  else if (isLocked && !isClosed)
                    const Icon(Icons.lock_outline, size: 14, color: Color(0xFFB45309))
                  else
                    const Icon(Icons.error_outline, size: 14, color: Color(0xFFF59E0B)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                hasSignature
                    ? 'Digital signature captured'
                    : (isLocked && !isClosed
                        ? 'Locked until all Balance Qty = 0'
                        : 'Missing signature'),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: hasSignature ? Colors.grey.shade700 : const Color(0xFFD97706),
                ),
              ),
            ],
          ),
        ),
        if (hasSignature) ...[
          GestureDetector(
            onTap: () => _showImagePreview(context, signatureUrl),
            child: Container(
              width: 50,
              height: 30,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey.shade300),
                borderRadius: BorderRadius.circular(4),
                color: Colors.white,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: _buildImage(signatureUrl, fit: BoxFit.contain),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (!isClosed)
          OutlinedButton(
            onPressed: isLocked ? null : onTakeSignature,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 32),
              side: BorderSide(
                color: isLocked
                    ? Colors.grey.shade300
                    : (hasSignature ? Colors.grey.shade400 : const Color(0xFF0284C7)),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            child: Text(
              isLocked
                  ? 'Locked'
                  : (hasSignature ? 'Re-sign' : 'Take Signature'),
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isLocked
                    ? Colors.grey.shade500
                    : (hasSignature ? const Color(0xFF0F172A) : const Color(0xFF0284C7)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPhotoRow(String urlsStr) {
    final urls = urlsStr.split('|||').where((u) => u.trim().isNotEmpty).toList();
    return SizedBox(
      height: 90,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: urls.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, idx) {
          final url = urls[idx];
          return GestureDetector(
            onTap: () => _showImagePreview(context, url),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _buildImage(url, width: 90, height: 90),
            ),
          );
        },
      ),
    );
  }

  List<Map<String, dynamic>> _resolveInstalledItems(Installation inst) {
    final notes = inst.notes ?? '';
    if (notes.isEmpty) return [];
    final match = RegExp(r'\[INSTALLED_ITEMS:\s*(\[.*?\])\s*\]').firstMatch(notes);
    if (match != null) {
      try {
        final list = jsonDecode(match.group(1)!) as List<dynamic>;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (_) {}
    }
    final textMatch = RegExp(r'Installed Items:\s*([^\n]+)').firstMatch(notes);
    if (textMatch != null) {
      final raw = textMatch.group(1)!;
      final parts = raw.split(',');
      final List<Map<String, dynamic>> items = [];
      for (final p in parts) {
        final itemStr = p.trim();
        if (itemStr.isEmpty) continue;
        final qtyMatch = RegExp(r'^(.*?)\s*\(Qty:\s*(\d+(?:\.\d+)?)\s*([a-zA-Z]*)\)').firstMatch(itemStr);
        if (qtyMatch != null) {
          items.add({
            'description': qtyMatch.group(1)?.trim() ?? itemStr,
            'qty': qtyMatch.group(2)!,
            'uom': qtyMatch.group(3)?.trim().isNotEmpty == true ? qtyMatch.group(3)!.trim() : 'NOS',
          });
        } else {
          items.add({'description': itemStr, 'qty': 1, 'uom': 'NOS'});
        }
      }
      return items;
    }
    return [];
  }

  // ---------------------------------------------------------------------------
  // NOC Handling & Signatures
  // ---------------------------------------------------------------------------

  Future<void> _loadAssociatedDealAndNoc([Installation? currentInst]) async {
    final supabase = ref.read(supabaseClientProvider);
    Installation? inst = currentInst;
    if (inst == null) {
      final list = ref.read(installationsProvider);
      try {
        inst = list.firstWhere((c) => c.id == widget.installationId);
      } catch (_) {
        final res = await supabase.from('installations').select().eq('id', widget.installationId).maybeSingle();
        if (res != null) {
          inst = Installation.fromJson(Map<String, dynamic>.from(res));
        }
      }
    }
    if (inst == null) {
      if (mounted) setState(() => _loadingNoc = false);
      return;
    }

    List<Map<String, dynamic>> allDeals = [];
    if (inst.customerId.isNotEmpty) {
      try {
        final dealsRes = await supabase
            .from('sales_pipelines')
            .select('*, customers(*), products(*), quotations(*)')
            .eq('customer_id', inst.customerId)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false);
        allDeals = List<Map<String, dynamic>>.from(dealsRes as List? ?? []);
      } catch (_) {}
    }

    final hasExplicitTag = RegExp(r'Deal ID:\s*([^\s\(\)\n]+)')
        .hasMatch(inst.notes ?? '');
    final deal = await _resolveDealForInstallation(inst, prefetchedDeals: allDeals);
    QgNocDocument? noc;
    if (deal != null && deal['id'] != null) {
      final dealId = deal['id'].toString();
      final docs = await QgNocRepository.instance.getDocumentsForPipeline(dealId);
      if (docs.isNotEmpty) {
        noc = docs.first;
      }
    }

    if (mounted) {
      setState(() {
        _customerDeals = allDeals;
        _hasExplicitDealTag = hasExplicitTag;
        _associatedDeal = deal;
        _nocDoc = noc;
        _loadingNoc = false;
      });
    }
  }

  Future<Map<String, dynamic>?> _resolveDealForInstallation(
    Installation installation, {
    List<Map<String, dynamic>>? prefetchedDeals,
  }) async {
    final supabase = ref.read(supabaseClientProvider);
    final notes = installation.notes ?? '';

    // Check notes for explicit Deal ID (e.g. DEAL-26-27-0028 or UUID)
    final matchBoth = RegExp(r'Deal ID:\s*([^\s\(\)\n]+)(?:\s*\(([0-9a-fA-F-]{36})\))?').firstMatch(notes);
    String? dealNum;
    String? dealUuid;
    if (matchBoth != null) {
      final g1 = matchBoth.group(1)?.trim();
      final g2 = matchBoth.group(2)?.trim();
      if (g2 != null && g2.isNotEmpty) {
        dealNum = g1;
        dealUuid = g2;
      } else if (g1 != null && g1.isNotEmpty) {
        if (RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(g1)) {
          dealUuid = g1;
        } else {
          dealNum = g1;
        }
      }
    }

    if (dealUuid != null && dealUuid.isNotEmpty) {
      try {
        final res = await supabase
            .from('sales_pipelines')
            .select('*, customers(*), products(*), quotations(*)')
            .eq('id', dealUuid)
            .maybeSingle();
        if (res != null) return Map<String, dynamic>.from(res);
      } catch (_) {}
    }

    if (dealNum != null && dealNum.isNotEmpty) {
      try {
        final res = await supabase
            .from('sales_pipelines')
            .select('*, customers(*), products(*), quotations(*)')
            .eq('deal_id', dealNum)
            .maybeSingle();
        if (res != null) return Map<String, dynamic>.from(res);
      } catch (_) {}
    }

    if (installation.customerId.isNotEmpty) {
      try {
        final list = prefetchedDeals ??
            List<Map<String, dynamic>>.from((await supabase
                    .from('sales_pipelines')
                    .select('*, customers(*), products(*), quotations(*)')
                    .eq('customer_id', installation.customerId)
                    .isFilter('deleted_at', null)
                    .order('created_at', ascending: false)) as List? ??
                []);
        if (list.length == 1) return list.first;
        if (list.length > 1) {
          // Exclude deals already explicitly claimed by OTHER installation tickets
          final claimedDealKeys = <String>{};
          try {
            final otherInsts = await supabase
                .from('installations')
                .select('id, notes')
                .eq('customer_id', installation.customerId);
            for (final raw in (otherInsts as List? ?? [])) {
              final row = raw as Map;
              if (row['id']?.toString() == installation.id) continue;
              final n = row['notes']?.toString() ?? '';
              final m = RegExp(
                r'Deal ID:\s*([^\s\(\)\n]+)(?:\s*\(([0-9a-fA-F-]{36})\))?',
              ).firstMatch(n);
              if (m != null) {
                final c1 = m.group(1)?.trim().toLowerCase();
                final c2 = m.group(2)?.trim().toLowerCase();
                if (c1 != null && c1.isNotEmpty) claimedDealKeys.add(c1);
                if (c2 != null && c2.isNotEmpty) claimedDealKeys.add(c2);
              }
            }
          } catch (_) {}

          final unclaimed = list.where((d) {
            final idLow = d['id']?.toString().toLowerCase() ?? '';
            final numLow = d['deal_id']?.toString().toLowerCase() ?? '';
            return !claimedDealKeys.contains(idLow) &&
                (numLow.isEmpty || !claimedDealKeys.contains(numLow));
          }).toList();

          final pool = unclaimed.isNotEmpty ? unclaimed : list;

          if (installation.productName != null && installation.productName!.isNotEmpty) {
            final pClean = installation.productName!.toLowerCase().trim();
            final prodMatches = pool.where((d) {
              final prodMap = d['products'] as Map?;
              final pName = (prodMap?['name'] ?? '').toString().toLowerCase();
              return pName.isNotEmpty &&
                  (pName.contains(pClean) || pClean.contains(pName));
            }).toList();
            if (prodMatches.length == 1) return prodMatches.first;
            if (prodMatches.isNotEmpty) {
              for (final d in prodMatches) {
                final dt = DateTime.tryParse(d['created_at']?.toString() ?? '');
                if (dt != null && !dt.isAfter(installation.createdAt)) {
                  return d;
                }
              }
              return prodMatches.first;
            }
          }

          for (final d in pool) {
            final dt = DateTime.tryParse(d['created_at']?.toString() ?? '');
            if (dt != null && !dt.isAfter(installation.createdAt)) {
              return d;
            }
          }
          return pool.first;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _takeNocSignatures(Installation installation) async {
    final isClosed = installation.status == 'closed' ||
        installation.status == 'resolved' ||
        installation.status == 'completed';
    final items = _resolveInstalledItems(installation);
    if (!_isStep5Satisfied(installation, items, isClosed)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'NOC locked: Save Installed Qty until all Balance Qty = 0 first.',
            ),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    if (_isPdfActionBusy) return;
    setState(() => _isPdfActionBusy = true);
    try {
      final deal = _associatedDeal ?? await _resolveDealForInstallation(installation);
      if (deal == null || deal['id'] == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not link this installation to a sales deal. Ensure the customer has a valid deal.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

    final initialCustName = _nocDoc?.customerSignatoryName?.isNotEmpty == true
        ? _nocDoc!.customerSignatoryName!
        : installation.customerName;
    final initialTechName = _nocDoc?.technicianName?.isNotEmpty == true
        ? _nocDoc!.technicianName!
        : (installation.technicianName?.isNotEmpty == true
            ? installation.technicianName!
            : (ref.read(currentProfileProvider)?.fullName ?? ''));

    // Fresh new signatures required for NOC - do not prefill signatures from Installation
    if (!mounted) return;
    final sigResult = await NocSignaturesDialog.show(
      context: context,
      customerName: installation.customerName,
      initialSignatoryName: initialCustName,
      initialTechnicianName: initialTechName,
    );

    if (sigResult == null) return;

    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Issuing & Signing NOC Certificate...', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ),
      ),
    );

      final supabase = ref.read(supabaseClientProvider);
      final dealId = deal['id'].toString();

      Map<String, dynamic>? qData;
      if (deal['quotations'] is Map) {
        qData = Map<String, dynamic>.from(deal['quotations'] as Map);
      } else if (deal['quotations'] is List && (deal['quotations'] as List).isNotEmpty) {
        qData = Map<String, dynamic>.from((deal['quotations'] as List).first as Map);
      }
      if (qData == null) {
        try {
          final qRes = await supabase
              .from('quotations')
              .select()
              .eq('pipeline_id', dealId)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          if (qRes != null) qData = Map<String, dynamic>.from(qRes);
        } catch (_) {}
      }

      final custMap = deal['customers'] is Map ? Map<String, dynamic>.from(deal['customers'] as Map) : null;
      final customerName = (custMap?['company_name'] as String? ?? custMap?['customer_name'] as String? ?? installation.customerName).trim();
      final siteAddress = (custMap?['address'] as String? ?? installation.customerAddress).trim();

      final prodMap = deal['products'] is Map ? Map<String, dynamic>.from(deal['products'] as Map) : null;
      final productName = (prodMap?['name'] as String? ?? installation.productName ?? 'Heat Pump / Equipment').trim();

      final equipmentLines = <NocEquipmentLine>[];
      if (qData != null && qData['line_items'] is List) {
        for (final item in (qData['line_items'] as List)) {
          if (item is Map) {
            final desc = item['description']?.toString() ?? item['name']?.toString() ?? '';
            final qty = (item['quantity'] ?? item['qty'] ?? 1) as num;
            final uom = item['uom']?.toString() ?? 'Nos';
            if (desc.isNotEmpty) {
              equipmentLines.add(NocEquipmentLine(
                product: productName,
                model: desc,
                quantity: qty.toInt(),
                uom: uom,
              ));
            }
          }
        }
      }
      if (equipmentLines.isEmpty) {
        equipmentLines.add(NocEquipmentLine(
          product: productName,
          model: productName,
          quantity: 1,
          uom: 'Nos',
        ));
      }

      final compConfig = await QgNocRepository.fetchCompanyDetailsFromTemplate(
        supabase,
        productId: deal['product_id']?.toString(),
        productName: productName,
      );
      final profile = await QgNocRepository.instance.getProfileForProduct(productName);
      final profileConfirmations = profile.confirmationLines
          .map((l) => l.replaceAll('{Product}', productName))
          .toList();
      final profileClosing = profile.closingSentence?.replaceAll('{Product}', productName) ??
          'This NOC is issued upon request for installation and operation of the $productName System.';

      final payload = QgNocPayload(
        companyName: compConfig['company_name'] ?? 'INSIYA TRADING CORPORATION',
        companyAddress: compConfig['company_address'] ?? 'Pune, Maharashtra',
        companyEmail: compConfig['company_email'] ?? 'info@insiyacorp.com',
        companyPhone: compConfig['company_phone'] ?? '+91 9292922992',
        companyWebsite: compConfig['company_website'] ?? 'www.insiyacorp.com',
        customerName: customerName,
        address: siteAddress,
        productName: productName,
        subject: 'No Objection Certificate for Installation & Commissioning of $productName.',
        date: DateTime.now(),
        equipmentLabel: profile.equipmentLabel.isNotEmpty ? profile.equipmentLabel : productName,
        equipmentLines: equipmentLines,
        workType: profile.workTypeText.replaceAll('{Product}', productName),
        wiring: 'Done',
        testing: 'Done',
        remark: 'All Installation & Commissioning work Completed as per work order',
        confirmations: profileConfirmations,
        closingSentence: profileClosing,
        customerSignatureUrl: sigResult.customerSignature,
        customerSignatoryName: sigResult.customerSignatoryName,
        technicianSignatureUrl: sigResult.technicianSignature,
        technicianName: sigResult.technicianName,
        wordingMode: NocWordingMode.templateExact,
        quotationNumber: qData?['quotation_number']?.toString(),
      );

      final pdfBytes = await PdfNocBuilder.buildNocPdf(payload);

      final issuedDoc = await QgNocRepository.finalizeAndIssueNoc(
        dealId: dealId,
        quotationId: qData?['id']?.toString(),
        customerName: customerName,
        siteAddress: siteAddress,
        productName: productName,
        wordingMode: NocWordingMode.templateExact,
        equipmentLines: equipmentLines,
        pdfBytes: pdfBytes,
        companySnapshot: compConfig,
        confirmations: profileConfirmations,
        closingSentence: profileClosing,
        customerSignatureUrl: sigResult.customerSignature,
        customerSignatoryName: sigResult.customerSignatoryName,
        technicianSignatureUrl: sigResult.technicianSignature,
        technicianName: sigResult.technicianName,
        overrideReason: 'Completed deal installation & commissioning verified for $productName',
      );

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        setState(() {
          _associatedDeal = deal;
          _nocDoc = issuedDoc;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✓ NOC Certificate issued & verified successfully!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );

        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PdfPreviewScreen(
              pdfBytes: pdfBytes,
              fileName: '${issuedDoc.nocNumber.replaceAll('/', '_')}.pdf',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating NOC: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPdfActionBusy = false);
      } else {
        _isPdfActionBusy = false;
      }
    }
  }

  void _showPdfLoadingDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: Card(
            elevation: 8,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(16)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    message,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<InstallationReportType?> _pickInstallationReportType() async {
    return showDialog<InstallationReportType>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Select Installation Report PDF',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildPdfTypeOption(
              ctx,
              type: InstallationReportType.full,
              icon: Icons.description_outlined,
              color: const Color(0xFF0284C7),
              title: 'Full Installation Report',
              subtitle: 'Complete report with all items & quantities',
            ),
            const SizedBox(height: 10),
            _buildPdfTypeOption(
              ctx,
              type: InstallationReportType.installedOnly,
              icon: Icons.check_circle_outline,
              color: const Color(0xFF10B981),
              title: 'Installed Qty Only',
              subtitle: 'Only items with installed quantity > 0',
            ),
            const SizedBox(height: 10),
            _buildPdfTypeOption(
              ctx,
              type: InstallationReportType.balanceOnly,
              icon: Icons.pending_actions_outlined,
              color: const Color(0xFFD97706),
              title: 'Balance Qty Only',
              subtitle: 'Only items with remaining balance quantity > 0',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Widget _buildPdfTypeOption(
    BuildContext ctx, {
    required InstallationReportType type,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
  }) {
    return InkWell(
      onTap: () => Navigator.pop(ctx, type),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE2E8F0)),
          borderRadius: BorderRadius.circular(12),
          color: const Color(0xFFF8FAFC),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Color(0xFF94A3B8), size: 20),
          ],
        ),
      ),
    );
  }

  Future<void> _viewInstallationPdf(Installation installation) async {
    if (_isPdfActionBusy) return;
    final reportType = await _pickInstallationReportType();
    if (reportType == null || !mounted) return;

    setState(() => _isPdfActionBusy = true);

    _showPdfLoadingDialog('Generating Installation Report...');

    try {
      final pdfBytes = await InstallationPdfService.generateCompletionReportPdf(
        installation,
        reportType: reportType,
      );
      final safeTicket =
          installation.ticketNumber.replaceAll(RegExp(r'[/\\?%*:|"<>]'), '_');
      final suffix = switch (reportType) {
        InstallationReportType.full => '',
        InstallationReportType.installedOnly => '_InstalledQty',
        InstallationReportType.balanceOnly => '_BalanceQty',
      };
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (ctx) => PdfPreviewScreen(
              pdfBytes: pdfBytes,
              fileName: 'InstallationReport_$safeTicket$suffix.pdf',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to generate report: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPdfActionBusy = false);
      } else {
        _isPdfActionBusy = false;
      }
    }
  }

  Future<void> _shareInstallationPdf(Installation installation) async {
    if (_isPdfActionBusy) return;
    final reportType = await _pickInstallationReportType();
    if (reportType == null || !mounted) return;

    setState(() => _isPdfActionBusy = true);

    _showPdfLoadingDialog('Preparing PDF for sharing...');

    try {
      final pdfBytes = await InstallationPdfService.generateCompletionReportPdf(
        installation,
        reportType: reportType,
      );
      final safeTicket =
          installation.ticketNumber.replaceAll(RegExp(r'[/\\?%*:|"<>]'), '_');
      final suffix = switch (reportType) {
        InstallationReportType.full => '',
        InstallationReportType.installedOnly => '_InstalledQty',
        InstallationReportType.balanceOnly => '_BalanceQty',
      };
      final filename = 'InstallationReport_$safeTicket$suffix.pdf';
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await InstallationPdfService.sharePdfBytes(
        pdfBytes,
        filename,
        'Installation Report for ${installation.ticketNumber}',
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to share report: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPdfActionBusy = false);
      } else {
        _isPdfActionBusy = false;
      }
    }
  }

  Future<void> _previewNoc(QgNocDocument doc) async {
    if (_isPdfActionBusy) return;
    final chosenSigned = await NocCopyPickerDialog.show(
      context,
      hasSignatures: doc.hasSignatures,
    );
    if (chosenSigned == null || !mounted) return;

    setState(() => _isPdfActionBusy = true);

    _showPdfLoadingDialog('Opening NOC Certificate...');

    try {
      final bytes = await PdfNocBuilder.buildNocPdf(
        doc.toPayload(includeSignatures: chosenSigned),
        includeSignatures: chosenSigned,
      );
      final suffix = chosenSigned ? 'Signed' : 'Blank';
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PdfPreviewScreen(
              pdfBytes: bytes,
              fileName: '${doc.nocNumber.replaceAll('/', '_')}_$suffix.pdf',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open NOC: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPdfActionBusy = false);
      } else {
        _isPdfActionBusy = false;
      }
    }
  }

  Future<void> _shareNoc(QgNocDocument doc) async {
    if (_isPdfActionBusy) return;
    final chosenSigned = await NocCopyPickerDialog.show(
      context,
      hasSignatures: doc.hasSignatures,
    );
    if (chosenSigned == null || !mounted) return;

    setState(() => _isPdfActionBusy = true);

    _showPdfLoadingDialog('Preparing NOC for sharing...');

    try {
      final bytes = await PdfNocBuilder.buildNocPdf(
        doc.toPayload(includeSignatures: chosenSigned),
        includeSignatures: chosenSigned,
      );
      final suffix = chosenSigned ? 'Signed' : 'Blank';
      final safeName = '${doc.nocNumber.replaceAll('/', '_')}_$suffix.pdf';
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await Printing.sharePdf(bytes: bytes, filename: safeName);
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to share NOC: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isPdfActionBusy = false);
      } else {
        _isPdfActionBusy = false;
      }
    }
  }

  Widget _buildNocSection(Installation installation) {
    final profile = ref.watch(currentProfileProvider);
    final isAdminOnly = (profile?.primaryRole.isAdminEquivalent == true) ||
        (profile?.roles.any((r) => r.isAdminEquivalent) == true);
    final isClosed = installation.status == 'closed' ||
        installation.status == 'resolved' ||
        installation.status == 'completed';
    final items = _resolveInstalledItems(installation);
    final bool step5Done = _isStep5Satisfied(installation, items, isClosed);
    final dealNum = _associatedDeal?['deal_id']?.toString().trim();
    final dealProd = (_associatedDeal?['products'] is Map)
        ? _associatedDeal!['products']['name']?.toString().trim()
        : null;
    final canSwitchDeal = _customerDeals.length > 1 && !isClosed && _nocDoc == null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _nocDoc != null ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _nocDoc != null ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _nocDoc != null
                    ? Icons.verified
                    : (step5Done ? Icons.assignment_outlined : Icons.lock_outline),
                color: _nocDoc != null
                    ? const Color(0xFF10B981)
                    : (step5Done ? const Color(0xFF0284C7) : const Color(0xFFB45309)),
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'No Objection Certificate (NOC)',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (_loadingNoc)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (_nocDoc != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Unlocked & Issued',
                    style: TextStyle(
                      color: Color(0xFF047857),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
          if (_associatedDeal != null || _customerDeals.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_associatedDeal != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFC7D2FE)),
                    ),
                    child: Text(
                      'Deal: ${dealNum?.isNotEmpty == true ? dealNum : _associatedDeal!['id']}${dealProd?.isNotEmpty == true ? ' • $dealProd' : ''}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF3730A3),
                      ),
                    ),
                  ),
                if (canSwitchDeal)
                  TextButton.icon(
                    onPressed: () => _selectDealForInstallation(installation),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: const Size(0, 28),
                    ),
                    icon: const Icon(Icons.swap_horiz, size: 15),
                    label: Text(
                      _hasExplicitDealTag ? 'Switch Deal' : 'Confirm Deal',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            _nocDoc != null
                ? 'Certificate No: ${_nocDoc!.nocNumber} • Both Customer & Technician signatures verified and printed on certificate.'
                : (step5Done
                    ? 'Capture customer & technician signatures to generate the official NOC for this deal.'
                    : 'Locked: Complete & save Installed Qty (all Balance Qty = 0) before taking NOC signatures & generating the certificate.'),
            style: TextStyle(
              fontSize: 12,
              color: _nocDoc == null && !step5Done
                  ? const Color(0xFFB45309)
                  : const Color(0xFF64748B),
              fontWeight: _nocDoc == null && !step5Done ? FontWeight.w500 : FontWeight.normal,
              height: 1.4,
            ),
          ),
          if (_nocDoc != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.person_pin_circle_outlined, size: 14, color: Color(0xFF64748B)),
                    const SizedBox(width: 4),
                    Text(
                      'Signatory: ${_nocDoc!.customerSignatoryName?.isNotEmpty == true ? _nocDoc!.customerSignatoryName! : _nocDoc!.customerName}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.engineering_outlined, size: 14, color: Color(0xFF64748B)),
                    const SizedBox(width: 4),
                    Text(
                      'Tech: ${_nocDoc!.technicianName?.isNotEmpty == true ? _nocDoc!.technicianName! : (installation.technicianName ?? 'Technician')}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                    ),
                  ],
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          if (_nocDoc != null)
            LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 380;
                final previewBtn = ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.picture_as_pdf, color: Colors.white, size: 18),
                  label: const Text('Preview NOC', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  onPressed: _isPdfActionBusy ? null : () => _previewNoc(_nocDoc!),
                );
                final shareBtn = ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.share, color: Colors.white, size: 18),
                  label: const Text('Share NOC', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  onPressed: _isPdfActionBusy ? null : () => _shareNoc(_nocDoc!),
                );
                final editBtn = OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  onPressed: (_isPdfActionBusy || !step5Done)
                      ? null
                      : () => _takeNocSignatures(installation),
                  child: Icon(
                    step5Done ? Icons.edit_outlined : Icons.lock_outline,
                    size: 18,
                    color: step5Done ? const Color(0xFF475569) : Colors.grey.shade400,
                  ),
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      previewBtn,
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: shareBtn),
                          if (isAdminOnly) ...[
                            const SizedBox(width: 8),
                            editBtn,
                          ],
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: previewBtn),
                    const SizedBox(width: 8),
                    Expanded(child: shareBtn),
                    if (isAdminOnly) ...[
                      const SizedBox(width: 8),
                      editBtn,
                    ],
                  ],
                );
              },
            )
          else
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: step5Done
                      ? const Color(0xFF4F46E5)
                      : Colors.grey.shade400,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: Icon(
                  step5Done ? Icons.draw_rounded : Icons.lock_outline,
                  color: Colors.white,
                  size: 18,
                ),
                label: Text(
                  step5Done
                      ? 'Take NOC Signatures & Generate'
                      : 'Locked: Save All Balance Qty = 0 First',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                onPressed: (_isPdfActionBusy || !step5Done)
                    ? null
                    : () => _takeNocSignatures(installation),
              ),
            ),
        ],
      ),
    );
  }
}
