// lib/features/admin/screens/whatsapp_logs_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';

class WhatsAppLogsScreen extends ConsumerStatefulWidget {
  final bool isEmbedded;
  const WhatsAppLogsScreen({super.key, this.isEmbedded = false});

  @override
  ConsumerState<WhatsAppLogsScreen> createState() => _WhatsAppLogsScreenState();
}

class _WhatsAppLogsScreenState extends ConsumerState<WhatsAppLogsScreen> {
  final _searchCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _consentEnabled = false;
  bool _loading = true;
  bool _savingPref = false;
  bool _processingQueue = false;
  String _statusFilter = 'all';
  List<Map<String, dynamic>> _logs = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final supabase = ref.read(supabaseClientProvider);
    final userId = ref.read(currentProfileProvider)?.id;

    try {
      if (userId != null && userId.isNotEmpty) {
        final pref = await supabase
            .from('notification_preferences')
            .select()
            .eq('user_id', userId)
            .maybeSingle();
        if (pref != null) {
          _phoneCtrl.text = pref['whatsapp_phone']?.toString() ?? '';
          _consentEnabled = pref['whatsapp_quotation_consent'] == true;
        }
      }

      final res = await supabase
          .from('whatsapp_message_logs')
          .select()
          .order('created_at', ascending: false)
          .limit(150);

      if (mounted) {
        setState(() {
          _logs = List<Map<String, dynamic>>.from(res as List? ?? []);
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _normalizePhone(String input) {
    final raw = input.trim();
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    if (raw.startsWith('+')) return '+$digits';
    if (digits.length == 10) return '+91$digits';
    return '+$digits';
  }

  Future<void> _savePreference() async {
    final userId = ref.read(currentProfileProvider)?.id;
    if (userId == null || userId.isEmpty) return;

    final normalized = _normalizePhone(_phoneCtrl.text);
    if (_consentEnabled && normalized.length < 11) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid WhatsApp number (e.g. +919876543210)'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _savingPref = true);
    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.from('notification_preferences').upsert({
        'user_id': userId,
        'whatsapp_phone': normalized.isEmpty ? null : normalized,
        'whatsapp_quotation_consent': _consentEnabled,
        'updated_by': userId,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      _phoneCtrl.text = normalized;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('WhatsApp notification preference saved!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save preference: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPref = false);
    }
  }

  Future<void> _processOutboxNow() async {
    if (_processingQueue) return;
    setState(() => _processingQueue = true);
    try {
      final supabase = ref.read(supabaseClientProvider);
      final res = await supabase.functions.invoke('process-notification-outbox');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Queue processed: ${res.data}')),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error processing queue: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _processingQueue = false);
    }
  }

  Future<void> _retryFailedLog(String outboxId) async {
    try {
      final supabase = ref.read(supabaseClientProvider);
      await supabase.functions.invoke(
        'retry-quotation-notification',
        body: {'outbox_id': outboxId},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Retry triggered!'),
            backgroundColor: Color(0xFF0284C7),
          ),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Retry failed: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = _searchCtrl.text.trim().toLowerCase();
    final filtered = _logs.where((row) {
      final st = (row['delivery_status'] ?? '').toString().toLowerCase();
      if (_statusFilter != 'all' && st != _statusFilter) return false;
      if (search.isNotEmpty) {
        final qt = (row['quotation_number'] ?? '').toString().toLowerCase();
        final name = (row['recipient_name'] ?? '').toString().toLowerCase();
        if (!qt.contains(search) && !name.contains(search)) return false;
      }
      return true;
    }).toList();

    final totalCount = _logs.length;
    final deliveredCount = _logs
        .where((r) =>
            r['delivery_status'] == 'delivered' ||
            r['delivery_status'] == 'read')
        .length;
    final pendingCount = _logs
        .where((r) =>
            r['delivery_status'] == 'queued' ||
            r['delivery_status'] == 'processing' ||
            r['delivery_status'] == 'sent')
        .length;
    final failedCount =
        _logs.where((r) => r['delivery_status'] == 'failed').length;

    final body = RefreshIndicator(
      onRefresh: _loadData,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Admin WhatsApp Contact & Consent Card
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.chat_outlined, size: 18, color: Color(0xFF16A34A)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'My Admin WhatsApp Notification Settings',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Enable consent and set your E.164 WhatsApp number to receive quotation PDF approval alerts.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 560;
                      final phoneField = TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'WhatsApp Number (E.164)',
                          hintText: '+919876543210',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      );
                      final consentSwitch = SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _consentEnabled,
                        onChanged: (v) => setState(() => _consentEnabled = v),
                        title: const Text(
                          'Receive Quotation PDF Alerts',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      );
                      final saveBtn = ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _savingPref ? null : _savePreference,
                        icon: const Icon(Icons.save_outlined, size: 16),
                        label: Text(_savingPref ? 'Saving...' : 'Save'),
                      );

                      if (isWide) {
                        return Row(
                          children: [
                            Expanded(flex: 2, child: phoneField),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: consentSwitch),
                            const SizedBox(width: 12),
                            saveBtn,
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          phoneField,
                          const SizedBox(height: 6),
                          consentSwitch,
                          const SizedBox(height: 6),
                          saveBtn,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Analytics Summary Cards
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _statCard('Total Messages', '$totalCount', const Color(0xFF0F172A)),
              _statCard('Delivered / Read', '$deliveredCount', const Color(0xFF10B981)),
              _statCard('Pending / Sent', '$pendingCount', const Color(0xFF0284C7)),
              _statCard('Failed', '$failedCount', const Color(0xFFEF4444)),
            ],
          ),
          const SizedBox(height: 14),

          // Search & Queue Controls
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Search quotation # or admin...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _processingQueue ? null : _processOutboxNow,
                icon: const Icon(Icons.sync, size: 16),
                label: Text(_processingQueue ? 'Processing...' : 'Flush Outbox'),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Status Filter Chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: ['all', 'queued', 'sent', 'delivered', 'read', 'failed']
                .map((st) => ChoiceChip(
                      label: Text(st.toUpperCase(), style: const TextStyle(fontSize: 11)),
                      selected: _statusFilter == st,
                      onSelected: (_) => setState(() => _statusFilter = st),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),

          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text(
                  'No WhatsApp message logs match the current filter.',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
              ),
            )
          else
            ...filtered.map((log) {
              final st = (log['delivery_status'] ?? 'queued').toString().toLowerCase();
              final outboxId = log['outbox_id']?.toString() ?? '';
              final qtNo = log['quotation_number']?.toString() ?? 'Quotation';
              final recipient = log['recipient_name']?.toString() ?? 'Admin';
              final masked = log['masked_phone']?.toString() ?? '••••';
              final errMsg = log['error_message']?.toString();
              final created = DateTime.tryParse(log['created_at']?.toString() ?? '');
              final timeLabel = created != null
                  ? DateFormat('dd MMM yyyy, hh:mm a').format(created.toLocal())
                  : '';

              final Color badgeColor = st == 'delivered' || st == 'read'
                  ? const Color(0xFF10B981)
                  : (st == 'failed' ? const Color(0xFFEF4444) : const Color(0xFF0284C7));

              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                child: ListTile(
                  title: Text(
                    '$qtNo • $recipient ($masked)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (timeLabel.isNotEmpty)
                        Text(timeLabel, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                      if (errMsg != null && errMsg.isNotEmpty)
                        Text(
                          errMsg,
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFFDC2626)),
                        ),
                    ],
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          st.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: badgeColor,
                          ),
                        ),
                      ),
                      if (st == 'failed' && outboxId.isNotEmpty)
                        IconButton(
                          tooltip: 'Retry',
                          icon: const Icon(Icons.refresh, color: Color(0xFF0284C7)),
                          onPressed: () => _retryFailedLog(outboxId),
                        ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );

    if (widget.isEmbedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('WhatsApp Logs')),
      body: body,
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return Container(
      width: 165,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }
}
