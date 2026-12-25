// lib/features/crm/widgets/prospect_communication_section.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pdf_preview_screen.dart';
import '../data/models/prospect_model.dart';
import '../providers/crm_providers.dart';
import '../services/crm_pdf_service.dart';

class ProspectCommunicationSection extends ConsumerWidget {
  final Prospect prospect;

  const ProspectCommunicationSection({super.key, required this.prospect});

  void _showAddLogDialog(BuildContext context, WidgetRef ref) {
    String selectedType = 'Call';
    final summaryCtrl = TextEditingController();
    final types = ['Call', 'WhatsApp', 'Meeting', 'Email', 'Site Visit', 'Note'];
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Add Communication Log',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: types.map((t) {
                    final selected = selectedType == t;
                    return ChoiceChip(
                      label: Text(t, style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      selectedColor: AppColors.primary,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : AppColors.textPrimary,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                      onSelected: (v) {
                        if (v) setDialogState(() => selectedType = t);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: summaryCtrl,
                  maxLines: 4,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Communication Summary *',
                    hintText: 'Enter details of the discussion...',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final text = summaryCtrl.text.trim();
                      if (text.isEmpty) return;
                      setDialogState(() => saving = true);
                      try {
                        await ref
                            .read(prospectCommunicationsProvider(prospect.id).notifier)
                            .logCommunication(type: selectedType, summary: text);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        setDialogState(() => saving = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Failed to save log: $e'),
                              backgroundColor: AppColors.error,
                            ),
                          );
                        }
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save Log'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadPdf(BuildContext context, WidgetRef ref) async {
    try {
      final notifier =
          ref.read(prospectCommunicationsProvider(prospect.id).notifier);
      if (!ref.read(prospectCommunicationsProvider(prospect.id)).hasValue) {
        await notifier.load();
      }
      final comms =
          ref.read(prospectCommunicationsProvider(prospect.id)).valueOrNull ??
              const [];
      final bytes = await CrmPdfService.generateProspectReportPdf(
        prospect: prospect,
        communications: comms,
      );
      final cleanName =
          prospect.name.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
      if (context.mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PdfPreviewScreen(
              pdfBytes: bytes,
              fileName:
                  '${cleanName}_Prospect_Comm_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating PDF: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commsAsync = ref.watch(prospectCommunicationsProvider(prospect.id));
    final dateFmt = DateFormat('dd MMM yyyy, hh:mm a');

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.forum_outlined,
                  size: 19, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Communication Log',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.picture_as_pdf_outlined,
                    size: 20, color: AppColors.primary),
                tooltip: 'Download Prospect Communication PDF',
                visualDensity: VisualDensity.compact,
                onPressed: () => _downloadPdf(context, ref),
              ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                onPressed: () => _showAddLogDialog(context, ref),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Log', style: TextStyle(fontSize: 12)),
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          commsAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (e, _) => Text(
              'Could not load communication logs: $e',
              style: const TextStyle(color: AppColors.error, fontSize: 12),
            ),
            data: (logs) {
              if (logs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: Text(
                      'No communication logs yet. Tap "Add Log" to record one.',
                      style: TextStyle(
                          fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                  ),
                );
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: logs.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 14, color: AppColors.divider),
                itemBuilder: (_, i) {
                  final c = logs[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primarySurface,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              c.type,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            dateFmt.format(c.createdAt.toLocal()),
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        c.summary,
                        style: const TextStyle(
                            fontSize: 13, color: AppColors.textPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'By ${c.loggedByName ?? 'Staff'}',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
