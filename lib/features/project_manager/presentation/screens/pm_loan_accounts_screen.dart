// lib/features/project_manager/presentation/screens/pm_loan_accounts_screen.dart

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:printing/printing.dart';

import '../../../../core/widgets/data_refresh_button.dart';
import '../../../../core/widgets/export_preview_dialog.dart';
import '../../../../core/widgets/pdf_preview_screen.dart';
import '../../data/models/pm_loan_account.dart';
import '../../data/services/pm_loan_export_service.dart';
import '../../providers/pm_company_provider.dart';
import '../../providers/pm_loan_providers.dart';
import '../../providers/pm_providers.dart';
import '../theme/pm_tokens.dart';
import '../widgets/pm_badge.dart';
import '../widgets/pm_button.dart';
import '../widgets/pm_card.dart';
import '../widgets/pm_stat_card.dart';

class PmLoanAccountsScreen extends ConsumerStatefulWidget {
  const PmLoanAccountsScreen({super.key});

  @override
  ConsumerState<PmLoanAccountsScreen> createState() =>
      _PmLoanAccountsScreenState();
}

class _PmLoanAccountsScreenState extends ConsumerState<PmLoanAccountsScreen> {
  final _searchCtrl = TextEditingController();
  final _currencyFmt =
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final _dateFmt = DateFormat('dd MMM yyyy');

  String _searchQuery = '';
  String _statusFilter = 'All';
  String? _selectedAccountId;
  String? _hoveredAccountId;
  String _txTypeFilter = 'All';

  String _emiCountdownLabel(DateTime nextDate) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(nextDate.year, nextDate.month, nextDate.day);
    final diff = target.difference(today).inDays;
    if (diff <= 0) return 'Due today';
    if (diff == 1) return 'Due tomorrow';
    return 'In $diff days';
  }

  Widget _animatedProgressBar({
    required double value,
    required Color color,
    required Color backgroundColor,
    double height = 6,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => LinearProgressIndicator(
          value: v,
          minHeight: height,
          backgroundColor: backgroundColor,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportPortfolioPdf(List<PmLoanAccount> accounts) async {
    if (accounts.isEmpty) return;
    final company = ref.read(pmActiveCompanyProvider);
    final bytes = await PmLoanExportService.generatePortfolioSummaryPdf(
      accounts: accounts,
      companyName: company.name,
    );
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          pdfBytes: bytes,
          fileName:
              'Loan_Portfolio_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
        ),
      ),
    );
  }

  Future<void> _exportPortfolioExcel(List<PmLoanAccount> accounts) async {
    if (accounts.isEmpty) return;
    final company = ref.read(pmActiveCompanyProvider);
    final Uint8List bytes =
        PmLoanExportService.generatePortfolioSummaryExcel(
      accounts: accounts,
      companyName: company.name,
    );
    final fileName =
        'Loan_Accounts_${DateFormat('yyyyMMdd').format(DateTime.now())}.xlsx';
    final previewRows = PmLoanExportService.buildPortfolioPreviewRows(accounts);
    if (!mounted) return;
    await ExportPreviewDialog.show(
      context,
      title: '${company.name} - Loan Accounts Register',
      fileName: fileName,
      headers: PmLoanExportService.portfolioExcelHeaders,
      rows: previewRows,
      fileBytes: bytes,
    );
  }

  Future<void> _downloadImportTemplate() async {
    final company = ref.read(pmActiveCompanyProvider);
    final bytes = PmLoanExportService.generateImportTemplateExcel(
      companyName: company.name,
    );
    const fileName = 'Loan_Accounts_Import_Template.xlsx';
    if (!mounted) return;
    await ExportPreviewDialog.show(
      context,
      title: 'Loan Accounts Import Template',
      fileName: fileName,
      headers: PmLoanExportService.portfolioExcelHeaders.sublist(1),
      rows: const [
        [
          'Loan',
          'Auto Loan',
          '',
          '₹ 14,00,000',
          '08-Feb-22',
          '₹ 67,000',
          '60408849557',
          'PERFECT ENGINEERING',
          'BOM',
          'Solar',
          '',
          'perfectsolarindia@gmail.com',
          '',
        ],
        [
          'Loan CC',
          'CC',
          '29-May-18',
          '₹ 1,30,00,000',
          '05-Jun-26',
          '₹ 8,500',
          '60307957012',
          'INSIYA TRADING CORPORATION',
          'BOM',
          'Trading',
          '',
          'insiyaindia@gmail.com',
          '',
        ],
      ],
      fileBytes: bytes,
    );
  }

  Future<void> _importPortfolioExcel(List<PmLoanAccount> existing) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      if (bytes.isEmpty) {
        throw StateError('Could not read the selected Excel file.');
      }

      final company = ref.read(pmActiveCompanyProvider);
      final rows = PmLoanExportService.parseImportExcel(
        bytes: bytes,
        companyId: company.id,
      );
      if (rows.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No valid loan rows found in Excel.')),
          );
        }
        return;
      }

      final repo = ref.read(pmLoanRepositoryProvider);
      final existingByAcno = <String, PmLoanAccount>{};
      for (final a in existing) {
        final acno = (a.loanAccountNumber ?? '').trim().toLowerCase();
        if (acno.isNotEmpty) existingByAcno[acno] = a;
      }

      int added = 0;
      int updated = 0;
      for (final row in rows) {
        final acno = (row['loan_account_number']?.toString() ?? '')
            .trim()
            .toLowerCase();
        final match = acno.isNotEmpty ? existingByAcno[acno] : null;
        if (match != null) {
          await repo.updateAccount(match.id, row);
          updated++;
        } else {
          await repo.createAccount(row);
          added++;
        }
      }

      ref.invalidate(pmLoanAccountsListProvider);
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(LucideIcons.circleCheck, color: Color(0xFF16A34A), size: 22),
              SizedBox(width: 8),
              Text('Loan Import Complete'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Added: $added new loan account(s)'),
              const SizedBox(height: 4),
              Text('Updated: $updated existing account(s) (matched by ACNO)'),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  Future<void> _exportAccountPdf(PmLoanAccount account) async {
    final company = ref.read(pmActiveCompanyProvider);
    final bytes = await PmLoanExportService.generateAccountStatementPdf(
      account: account,
      companyName: company.name,
    );
    if (!mounted) return;
    final safeName =
        account.accountName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          pdfBytes: bytes,
          fileName:
              'Loan_${safeName}_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf',
        ),
      ),
    );
  }

  Future<void> _exportAccountExcel(PmLoanAccount account) async {
    final company = ref.read(pmActiveCompanyProvider);
    final Uint8List bytes =
        PmLoanExportService.generateAccountStatementExcel(
      account: account,
      companyName: company.name,
    );
    final safeName =
        account.accountName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
    await Printing.sharePdf(
      bytes: bytes,
      filename:
          'Loan_${safeName}_${DateFormat('yyyyMMdd').format(DateTime.now())}.xlsx',
    );
  }

  void _openAccountForm([PmLoanAccount? editing]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LoanAccountFormDialog(editing: editing),
    );
  }

  void _openDebitDialog(PmLoanAccount account, [PmLoanTransaction? editing]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _LoanTransactionDialog(
        account: account,
        editing: editing,
      ),
    );
  }

  Future<void> _deleteAccount(PmLoanAccount account) async {
    final pm = context.pm;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Loan Account?'),
        content: Text(
          'Delete "${account.accountName}" and all ${account.transactions.length} recorded debit/repayment entries? This cannot be undone.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: pm.destructive),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(pmLoanRepositoryProvider).deleteAccount(account.id);
      if (_selectedAccountId == account.id) {
        setState(() => _selectedAccountId = null);
      }
      ref.invalidate(pmLoanAccountsListProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete account: $e')),
        );
      }
    }
  }

  Future<void> _deleteTransaction(PmLoanTransaction tx) async {
    final pm = context.pm;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Entry?'),
        content: Text(
          'Delete ${tx.entryType} of ${_currencyFmt.format(tx.totalAmount)} on ${_dateFmt.format(tx.date)}?',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: pm.destructive),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(pmLoanRepositoryProvider).deleteTransaction(tx.id);
      ref.invalidate(pmLoanAccountsListProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete entry: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final activeCompany = ref.watch(pmActiveCompanyProvider);
    final accountsAsync = ref.watch(pmLoanAccountsListProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: pm.background,
        body: SafeArea(
          child: accountsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.triangleAlert,
                        size: 38, color: pm.destructive),
                    const SizedBox(height: 12),
                    Text(
                      'Could not load Loan Accounts.\nPlease ensure migration 20261225010000_loan_accounts.sql is applied.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: pm.mutedForeground, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      err.toString(),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: pm.destructive, fontSize: 11.5),
                    ),
                    const SizedBox(height: 14),
                    PmButton(
                      variant: PmButtonVariant.outline,
                      onPressed: () =>
                          ref.invalidate(pmLoanAccountsListProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (accounts) {
              final selected = _selectedAccountId == null
                  ? null
                  : accounts
                      .where((a) => a.id == _selectedAccountId)
                      .firstOrNull;
              final isDetail = selected != null;
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final isIncomingDetail =
                      child.key is ValueKey<String> &&
                          (child.key as ValueKey<String>)
                              .value
                              .startsWith('detail-');
                  final beginOffset = isIncomingDetail
                      ? const Offset(0.04, 0)
                      : const Offset(-0.04, 0);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: beginOffset,
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: isDetail
                    ? KeyedSubtree(
                        key: ValueKey<String>('detail-${selected.id}'),
                        child: _buildAccountDetailView(
                            pm, activeCompany.name, selected),
                      )
                    : KeyedSubtree(
                        key: const ValueKey<String>('portfolio'),
                        child: _buildPortfolioView(
                            pm, activeCompany.name, accounts),
                      ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPortfolioView(
    PmTokens pm,
    String companyName,
    List<PmLoanAccount> allAccounts,
  ) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = allAccounts.where((a) {
      if (_statusFilter != 'All' && a.status != _statusFilter) return false;
      if (q.isEmpty) return true;
      return a.accountName.toLowerCase().contains(q) ||
          a.lenderName.toLowerCase().contains(q) ||
          (a.loanAccountNumber ?? '').toLowerCase().contains(q) ||
          a.loanType.toLowerCase().contains(q);
    }).toList();

    final totDisbursed =
        filtered.fold(0.0, (s, a) => s + a.totalDisbursed);
    final totPrincipal =
        filtered.fold(0.0, (s, a) => s + a.totalPrincipalPaid);
    final totIntCharges = filtered.fold(
        0.0, (s, a) => s + a.totalInterestPaid + a.totalOtherCharges);
    final totOutstanding =
        filtered.fold(0.0, (s, a) => s + a.outstandingBalance);
    final activeAccounts =
        allAccounts.where((a) => a.status == 'Active').toList();
    final totalMonthlyEmi =
        activeAccounts.fold(0.0, (s, a) => s + a.emiAmount);
    final upcomingList = activeAccounts
        .where((a) => a.nextEmiDate != null)
        .toList()
      ..sort((a, b) => a.nextEmiDate!.compareTo(b.nextEmiDate!));
    final nextDueLoan = upcomingList.isNotEmpty ? upcomingList.first : null;

    int countForStatus(String s) => s == 'All'
        ? allAccounts.length
        : allAccounts.where((a) => a.status == s).length;

    return Column(
      children: [
        // Header
        LayoutBuilder(
          builder: (context, c) {
            final isCompact = c.maxWidth < 640;
            return Container(
              padding: EdgeInsets.symmetric(
                  horizontal: isCompact ? 12 : 16, vertical: 12),
              decoration: BoxDecoration(
                color: pm.card,
                border: Border(bottom: BorderSide(color: pm.border)),
              ),
              child: Row(
                children: [
                  if (context.canPop()) ...[
                    IconButton(
                      icon: const Icon(LucideIcons.arrowLeft, size: 20),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => context.pop(),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Loan Accounts',
                          style: TextStyle(
                            fontSize: isCompact ? 16 : 18,
                            fontWeight: FontWeight.bold,
                            color: pm.foreground,
                          ),
                        ),
                        Text(
                          '$companyName • EMI & Repayment Register',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, color: pm.mutedForeground),
                        ),
                      ],
                    ),
                  ),
                  if (!isCompact) ...[
                    PmButton(
                      variant: PmButtonVariant.outline,
                      onPressed: _downloadImportTemplate,
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.fileSpreadsheet, size: 14),
                          SizedBox(width: 6),
                          Text('Template'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PmButton(
                      variant: PmButtonVariant.outline,
                      onPressed: () => _importPortfolioExcel(filtered),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.fileUp, size: 14),
                          SizedBox(width: 6),
                          Text('Import'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PmButton(
                      variant: PmButtonVariant.outline,
                      onPressed: filtered.isEmpty
                          ? null
                          : () => _exportPortfolioExcel(filtered),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.table_view_rounded, size: 15),
                          SizedBox(width: 6),
                          Text('Excel'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PmButton(
                      variant: PmButtonVariant.outline,
                      onPressed: filtered.isEmpty
                          ? null
                          : () => _exportPortfolioPdf(filtered),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.picture_as_pdf_rounded, size: 15),
                          SizedBox(width: 6),
                          Text('PDF'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else ...[
                    PopupMenuButton<String>(
                      tooltip: 'Import / Export',
                      icon: const Icon(Icons.more_vert, size: 20),
                      onSelected: (v) {
                        if (v == 'template') _downloadImportTemplate();
                        if (v == 'import') _importPortfolioExcel(filtered);
                        if (v == 'excel' && filtered.isNotEmpty) {
                          _exportPortfolioExcel(filtered);
                        }
                        if (v == 'pdf' && filtered.isNotEmpty) {
                          _exportPortfolioPdf(filtered);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'template',
                          child: Row(
                            children: [
                              Icon(LucideIcons.fileSpreadsheet,
                                  size: 16, color: Color(0xFF0284C7)),
                              SizedBox(width: 10),
                              Text('Import Template'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'import',
                          child: Row(
                            children: [
                              Icon(LucideIcons.fileUp,
                                  size: 16, color: Color(0xFF15803D)),
                              SizedBox(width: 10),
                              Text('Import Excel'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'excel',
                          enabled: filtered.isNotEmpty,
                          child: const Row(
                            children: [
                              Icon(Icons.table_view_rounded,
                                  size: 16, color: Color(0xFF2563EB)),
                              SizedBox(width: 10),
                              Text('Export Excel'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'pdf',
                          enabled: filtered.isNotEmpty,
                          child: const Row(
                            children: [
                              Icon(Icons.picture_as_pdf_rounded,
                                  size: 16, color: Color(0xFFDC2626)),
                              SizedBox(width: 10),
                              Text('Export PDF'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                  PmButton(
                    size: isCompact ? PmButtonSize.sm : PmButtonSize.md,
                    onPressed: () => _openAccountForm(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.plus, size: 14),
                        const SizedBox(width: 5),
                        Text(isCompact ? 'Add' : 'Add Loan'),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        Expanded(
          child: RefreshIndicator(
            onRefresh: () => refreshWithFeedback(
              context,
              () => ref.refresh(pmLoanAccountsListProvider.future),
            ),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // KPI Cards
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile = constraints.maxWidth < 720;
                    final cards = [
                      PmStatCard(
                        title: isMobile ? 'Disbursed' : 'Total Disbursed',
                        value: _currencyFmt.format(totDisbursed),
                        icon: Icon(LucideIcons.landmark,
                            color: pm.primary, size: 20),
                        accentColor: pm.primary,
                      ),
                      PmStatCard(
                        title: isMobile ? 'Principal Paid' : 'Principal Repaid',
                        value: _currencyFmt.format(totPrincipal),
                        icon: Icon(LucideIcons.circleCheck,
                            color: pm.success, size: 20),
                        accentColor: pm.success,
                      ),
                      PmStatCard(
                        title: isMobile ? 'Interest/Fees' : 'Interest & Charges',
                        value: _currencyFmt.format(totIntCharges),
                        icon: Icon(LucideIcons.percent,
                            color: pm.warning, size: 20),
                        accentColor: pm.warning,
                      ),
                      PmStatCard(
                        title: isMobile ? 'Outstanding' : 'Outstanding Balance',
                        value: _currencyFmt.format(totOutstanding),
                        icon: Icon(LucideIcons.wallet,
                            color: totOutstanding > 0
                                ? pm.destructive
                                : pm.success,
                            size: 20),
                        accentColor:
                            totOutstanding > 0 ? pm.destructive : pm.success,
                      ),
                    ];

                    if (!isMobile) {
                      return Row(
                        children: cards
                            .map((c) => Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5),
                                    child: c,
                                  ),
                                ))
                            .toList(),
                      );
                    }
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: cards
                          .map((c) => SizedBox(
                                width: (constraints.maxWidth - 10) / 2,
                                child: c,
                              ))
                          .toList(),
                    );
                  },
                ),
                if (totalMonthlyEmi > 0 || nextDueLoan != null || activeAccounts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  PmCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    child: Wrap(
                      spacing: 20,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.activity,
                                size: 15, color: pm.primary),
                            const SizedBox(width: 6),
                            Text(
                              '${activeAccounts.length} active loan${activeAccounts.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: pm.foreground),
                            ),
                          ],
                        ),
                        if (totalMonthlyEmi > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(LucideIcons.repeat,
                                  size: 14, color: pm.mutedForeground),
                              const SizedBox(width: 6),
                              Text(
                                'Total Monthly EMI: ',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: pm.mutedForeground),
                              ),
                              Text(
                                _currencyFmt.format(totalMonthlyEmi),
                                style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: pm.foreground),
                              ),
                            ],
                          ),
                        if (nextDueLoan != null &&
                            nextDueLoan.nextEmiDate != null)
                          InkWell(
                            onTap: () => setState(() {
                              _txTypeFilter = 'All';
                              _selectedAccountId = nextDueLoan.id;
                            }),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.calendarClock,
                                      size: 14, color: pm.warning),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Next EMI: ${nextDueLoan.accountName} • ${_dateFmt.format(nextDueLoan.nextEmiDate!)}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: pm.foreground),
                                  ),
                                  const SizedBox(width: 6),
                                  PmBadge(
                                    label: _emiCountdownLabel(
                                        nextDueLoan.nextEmiDate!),
                                    variant: PmBadgeVariant.warning,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                // Search & Status Filter
                PmCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        decoration: InputDecoration(
                          hintText:
                              'Search loan name, lender, LAN or type...',
                          prefixIcon: Icon(LucideIcons.search,
                              size: 16, color: pm.mutedForeground),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(LucideIcons.x, size: 16),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: pm.border),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: ['All', ...PmLoanTypes.statuses].map((s) {
                            final selected = _statusFilter == s;
                            final cnt = countForStatus(s);
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text('$s ($cnt)',
                                    style: const TextStyle(fontSize: 12)),
                                selected: selected,
                                selectedColor: pm.primary,
                                labelStyle: TextStyle(
                                  color: selected
                                      ? pm.primaryForeground
                                      : pm.mutedForeground,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                                onSelected: (_) =>
                                    setState(() => _statusFilter = s),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: filtered.isEmpty
                      ? KeyedSubtree(
                          key: ValueKey('empty-$_statusFilter-$q'),
                          child: PmCard(
                            padding: const EdgeInsets.all(36),
                            child: Column(
                              children: [
                                Icon(LucideIcons.landmark,
                                    size: 40, color: pm.mutedForeground),
                                const SizedBox(height: 10),
                                Text(
                                  'No loan accounts found',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                      color: pm.foreground),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Add a bank, NBFC, vehicle, or director loan to track EMIs & debits.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: pm.mutedForeground),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Column(
                          key: ValueKey(
                              'list-$_statusFilter-$q-${filtered.length}'),
                          children: filtered
                              .map((acc) => _buildLoanAccountCard(pm, acc))
                              .toList(),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoanAccountCard(PmTokens pm, PmLoanAccount acc) {
    final badgeVariant = acc.status == 'Active'
        ? PmBadgeVariant.success
        : (acc.status == 'Closed'
            ? PmBadgeVariant.secondary
            : PmBadgeVariant.warning);
    final isHovered = _hoveredAccountId == acc.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hoveredAccountId = acc.id),
        onExit: (_) {
          if (_hoveredAccountId == acc.id) {
            setState(() => _hoveredAccountId = null);
          }
        },
        child: InkWell(
          onTap: () => setState(() {
            _txTypeFilter = 'All';
            _selectedAccountId = acc.id;
          }),
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: pm.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isHovered
                    ? pm.primary.withValues(alpha: 0.45)
                    : pm.border,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isHovered ? 0.06 : 0.02),
                  blurRadius: isHovered ? 14 : 6,
                  offset: Offset(0, isHovered ? 4 : 2),
                ),
              ],
            ),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: pm.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(LucideIcons.landmark,
                          size: 20, color: pm.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                acc.accountName,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: pm.foreground,
                                ),
                              ),
                              PmBadge(label: acc.status, variant: badgeVariant),
                              if (acc.interestRate > 0)
                                PmBadge(
                                  label:
                                      '${acc.interestRate.toStringAsFixed(acc.interestRate % 1 == 0 ? 0 : 2)}% ${acc.rateType}',
                                  variant: PmBadgeVariant.info,
                                ),
                              if (acc.nextEmiDate != null)
                                PmBadge(
                                  label:
                                      'Next EMI: ${_dateFmt.format(acc.nextEmiDate!)} (${_emiCountdownLabel(acc.nextEmiDate!)})',
                                  variant: PmBadgeVariant.warning,
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${acc.lenderName}'
                            '${(acc.branch ?? '').isNotEmpty ? ' (${acc.branch})' : ''}'
                            '${(acc.loanAccountNumber ?? '').isNotEmpty ? ' • LAN: ${acc.loanAccountNumber}' : ''}'
                            ' • ${acc.loanType}',
                            style: TextStyle(
                                fontSize: 12, color: pm.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    PmButton(
                      size: PmButtonSize.sm,
                      variant: PmButtonVariant.outline,
                      onPressed: () => _openDebitDialog(acc),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.minus, size: 13),
                          SizedBox(width: 4),
                          Text('Add Debit'),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    _MiniMetric('Disbursed',
                        _currencyFmt.format(acc.totalDisbursed), pm.foreground),
                    if (acc.sanctionedAmount > 0 &&
                        acc.sanctionedAmount != acc.totalDisbursed)
                      _MiniMetric(
                          'Sanctioned',
                          _currencyFmt.format(acc.sanctionedAmount),
                          pm.mutedForeground),
                    _MiniMetric('Principal Paid',
                        _currencyFmt.format(acc.totalPrincipalPaid), pm.success),
                    _MiniMetric(
                        'Interest + Fees',
                        _currencyFmt.format(
                            acc.totalInterestPaid + acc.totalOtherCharges),
                        pm.warning),
                    _MiniMetric(
                        'Outstanding',
                        _currencyFmt.format(acc.outstandingBalance),
                        acc.outstandingBalance > 0
                            ? pm.destructive
                            : pm.success),
                    if (acc.emiAmount > 0)
                      _MiniMetric(
                          'Monthly EMI',
                          '${_currencyFmt.format(acc.emiAmount)}${acc.dueDay != null ? ' (Due ${acc.dueDay}th)' : ''}',
                          pm.primary),
                    if (acc.maturityDate != null)
                      _MiniMetric(
                          'Maturity',
                          _dateFmt.format(acc.maturityDate!),
                          pm.mutedForeground),
                  ],
                ),
                const SizedBox(height: 10),
                _animatedProgressBar(
                  value: acc.repaymentProgress,
                  color: pm.success,
                  backgroundColor: pm.border,
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${(acc.repaymentProgress * 100).toStringAsFixed(1)}% principal repaid'
                      '${acc.tenureMonths > 0 ? ' • ${acc.emisPaid}/${acc.tenureMonths} EMIs (${acc.remainingEmis} left)' : ''}',
                      style: TextStyle(fontSize: 11, color: pm.mutedForeground),
                    ),
                    Text(
                      '${acc.transactions.length} ${acc.transactions.length == 1 ? 'entry' : 'entries'} • View details →',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: pm.primary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── SINGLE LOAN ACCOUNT DETAIL VIEW ──────────────────────────
  Widget _buildAccountDetailView(
    PmTokens pm,
    String companyName,
    PmLoanAccount acc,
  ) {
    double runningBal = acc.baseDisbursed;
    final allRowsWithBalance = acc.transactions.map((t) {
      if (t.isDisbursal) {
        runningBal += t.totalAmount;
      } else {
        runningBal =
            (runningBal - t.principalAmount).clamp(0.0, double.infinity);
      }
      return (tx: t, balance: runningBal);
    }).toList();

    final availableTypes = <String>{
      'All',
      ...allRowsWithBalance.map((r) => r.tx.entryType),
    }.toList();
    final activeTxFilter =
        availableTypes.contains(_txTypeFilter) ? _txTypeFilter : 'All';
    final rowsWithBalance = activeTxFilter == 'All'
        ? allRowsWithBalance
        : allRowsWithBalance
            .where((r) => r.tx.entryType == activeTxFilter)
            .toList();

    final badgeVariant = acc.status == 'Active'
        ? PmBadgeVariant.success
        : (acc.status == 'Closed'
            ? PmBadgeVariant.secondary
            : PmBadgeVariant.warning);

    return Column(
      children: [
        // Detail Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: pm.card,
            border: Border(bottom: BorderSide(color: pm.border)),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(LucideIcons.arrowLeft, size: 20),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _selectedAccountId = null),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      acc.accountName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: pm.foreground,
                      ),
                    ),
                    Text(
                      '${acc.lenderName}'
                      '${(acc.loanAccountNumber ?? '').isNotEmpty ? ' • ${acc.loanAccountNumber}' : ''}'
                      ' • ${acc.interestRate}% (${acc.rateType})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 11.5, color: pm.mutedForeground),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.pencil, size: 18),
                tooltip: 'Edit Loan Account',
                onPressed: () => _openAccountForm(acc),
              ),
              IconButton(
                icon: Icon(LucideIcons.trash2, size: 18, color: pm.destructive),
                tooltip: 'Delete Loan Account',
                onPressed: () => _deleteAccount(acc),
              ),
              IconButton(
                icon: const Icon(LucideIcons.sheet, size: 18),
                tooltip: 'Export Statement Excel',
                onPressed: () => _exportAccountExcel(acc),
              ),
              IconButton(
                icon: const Icon(LucideIcons.fileText, size: 18),
                tooltip: 'Export Statement PDF',
                onPressed: () => _exportAccountPdf(acc),
              ),
              const SizedBox(width: 4),
              PmButton(
                size: PmButtonSize.sm,
                onPressed: () => _openDebitDialog(acc),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.plus, size: 14),
                    SizedBox(width: 5),
                    Text('Add Debit'),
                  ],
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // 4 KPI Cards
              LayoutBuilder(
                builder: (context, constraints) {
                  final isMobile = constraints.maxWidth < 720;
                  final cards = [
                    PmStatCard(
                      title: 'Disbursed',
                      value: _currencyFmt.format(acc.totalDisbursed),
                      icon: Icon(LucideIcons.landmark,
                          color: pm.primary, size: 20),
                      accentColor: pm.primary,
                    ),
                    PmStatCard(
                      title: 'Principal Paid',
                      value: _currencyFmt.format(acc.totalPrincipalPaid),
                      icon: Icon(LucideIcons.circleCheck,
                          color: pm.success, size: 20),
                      accentColor: pm.success,
                    ),
                    PmStatCard(
                      title: 'Interest & Fees',
                      value: _currencyFmt
                          .format(acc.totalInterestPaid + acc.totalOtherCharges),
                      icon: Icon(LucideIcons.percent,
                          color: pm.warning, size: 20),
                      accentColor: pm.warning,
                    ),
                    PmStatCard(
                      title: 'Outstanding',
                      value: _currencyFmt.format(acc.outstandingBalance),
                      icon: Icon(LucideIcons.wallet,
                          color: acc.outstandingBalance > 0
                              ? pm.destructive
                              : pm.success,
                          size: 20),
                      accentColor: acc.outstandingBalance > 0
                          ? pm.destructive
                          : pm.success,
                    ),
                  ];

                  if (!isMobile) {
                    return Row(
                      children: cards
                          .map((c) => Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 5),
                                  child: c,
                                ),
                              ))
                          .toList(),
                    );
                  }
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: cards
                        .map((c) => SizedBox(
                              width: (constraints.maxWidth - 10) / 2,
                              child: c,
                            ))
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 14),

              // Loan Overview & Key Terms
              PmCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.info, size: 15, color: pm.primary),
                            const SizedBox(width: 6),
                            Text(
                              'Loan Overview & Terms',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: pm.foreground,
                              ),
                            ),
                          ],
                        ),
                        PmBadge(label: acc.status, variant: badgeVariant),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, c) {
                        final cols = c.maxWidth >= 900
                            ? 4
                            : (c.maxWidth >= 560 ? 3 : 2);
                        final tileWidth =
                            (c.maxWidth - (cols - 1) * 12) / cols;
                        final items = <Widget>[
                          _DetailInfoTile(
                            label: 'Lender',
                            value: acc.lenderName,
                            sub: (acc.branch ?? '').isNotEmpty
                                ? 'Branch: ${acc.branch}'
                                : null,
                          ),
                          _DetailInfoTile(
                            label: 'Loan Account No. (LAN)',
                            value: (acc.loanAccountNumber ?? '').isNotEmpty
                                ? acc.loanAccountNumber!
                                : '—',
                          ),
                          _DetailInfoTile(
                            label: 'Loan Type',
                            value: acc.loanType,
                          ),
                          _DetailInfoTile(
                            label: 'Interest Rate',
                            value: acc.interestRate > 0
                                ? '${acc.interestRate.toStringAsFixed(acc.interestRate % 1 == 0 ? 0 : 2)}% p.a.'
                                : '—',
                            sub: acc.rateType,
                          ),
                          _DetailInfoTile(
                            label: 'Sanctioned Amount',
                            value: acc.sanctionedAmount > 0
                                ? _currencyFmt.format(acc.sanctionedAmount)
                                : '—',
                            sub: acc.additionalDisbursals > 0
                                ? '+${_currencyFmt.format(acc.additionalDisbursals)} extra disbursal'
                                : null,
                          ),
                          _DetailInfoTile(
                            label: 'Monthly EMI',
                            value: acc.emiAmount > 0
                                ? _currencyFmt.format(acc.emiAmount)
                                : '—',
                            sub: acc.dueDay != null
                                ? 'Due on ${acc.dueDay}th of month'
                                : null,
                          ),
                          _DetailInfoTile(
                            label: 'Tenure & EMIs',
                            value: acc.tenureMonths > 0
                                ? '${acc.tenureMonths} months'
                                : '—',
                            sub: acc.tenureMonths > 0
                                ? '${acc.emisPaid} paid • ${acc.remainingEmis} remaining'
                                : '${acc.emisPaid} EMIs recorded',
                          ),
                          _DetailInfoTile(
                            label: 'Next EMI Date',
                            value: acc.nextEmiDate != null
                                ? _dateFmt.format(acc.nextEmiDate!)
                                : '—',
                            sub: acc.nextEmiDate != null
                                ? _emiCountdownLabel(acc.nextEmiDate!)
                                : null,
                            highlightColor: acc.nextEmiDate != null
                                ? pm.warning
                                : null,
                          ),
                          _DetailInfoTile(
                            label: 'Disbursal Date',
                            value: acc.disbursalDate != null
                                ? _dateFmt.format(acc.disbursalDate!)
                                : '—',
                          ),
                          _DetailInfoTile(
                            label: 'EMI Start Date',
                            value: acc.emiStartDate != null
                                ? _dateFmt.format(acc.emiStartDate!)
                                : '—',
                          ),
                          _DetailInfoTile(
                            label: 'Maturity Date',
                            value: acc.maturityDate != null
                                ? _dateFmt.format(acc.maturityDate!)
                                : '—',
                          ),
                          _DetailInfoTile(
                            label: 'Total Debited',
                            value: _currencyFmt.format(acc.totalDebited),
                            sub:
                                'Prin: ${_currencyFmt.format(acc.totalPrincipalPaid)} • Int/Fees: ${_currencyFmt.format(acc.totalInterestPaid + acc.totalOtherCharges)}',
                          ),
                        ];
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: items
                              .map((w) => SizedBox(width: tileWidth, child: w))
                              .toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Repayment Progress',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: pm.mutedForeground,
                          ),
                        ),
                        Text(
                          '${(acc.repaymentProgress * 100).toStringAsFixed(1)}% principal repaid',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: pm.success,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _animatedProgressBar(
                      value: acc.repaymentProgress,
                      color: pm.success,
                      backgroundColor: pm.border,
                      height: 8,
                    ),
                    if ((acc.notes ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: pm.muted.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: pm.border),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(LucideIcons.stickyNote,
                                size: 14, color: pm.mutedForeground),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                acc.notes!.trim(),
                                style: TextStyle(
                                    fontSize: 12, color: pm.foreground),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              PmCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Debit & Repayment Ledger (${rowsWithBalance.length})',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: pm.foreground,
                          ),
                        ),
                        if (acc.nextEmiDate != null)
                          PmBadge(
                            label:
                                'Next EMI: ${_dateFmt.format(acc.nextEmiDate!)}',
                            variant: PmBadgeVariant.info,
                          ),
                      ],
                    ),
                    if (availableTypes.length > 2) ...[
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: availableTypes.map((type) {
                            final selected = activeTxFilter == type;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(type,
                                    style: const TextStyle(fontSize: 11.5)),
                                selected: selected,
                                selectedColor: pm.primary,
                                visualDensity: VisualDensity.compact,
                                labelStyle: TextStyle(
                                  color: selected
                                      ? pm.primaryForeground
                                      : pm.mutedForeground,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                                onSelected: (_) =>
                                    setState(() => _txTypeFilter = type),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (rowsWithBalance.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No debit entries yet. Click "Add Debit" to record an EMI, charge, or repayment.',
                            style: TextStyle(
                                color: pm.mutedForeground, fontSize: 13),
                          ),
                        ),
                      )
                    else
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowColor: WidgetStateProperty.all(
                            pm.muted.withValues(alpha: 0.6),
                          ),
                          columns: const [
                            DataColumn(label: Text('#')),
                            DataColumn(label: Text('Date')),
                            DataColumn(label: Text('Entry Type')),
                            DataColumn(label: Text('EMI #')),
                            DataColumn(label: Text('Mode')),
                            DataColumn(label: Text('Ref / UTR')),
                            DataColumn(label: Text('Total'), numeric: true),
                            DataColumn(label: Text('Principal'), numeric: true),
                            DataColumn(label: Text('Interest'), numeric: true),
                            DataColumn(label: Text('Charges'), numeric: true),
                            DataColumn(label: Text('Balance'), numeric: true),
                            DataColumn(label: Text('Actions')),
                          ],
                          rows: [
                            for (int i = 0; i < rowsWithBalance.length; i++)
                              DataRow(
                                cells: [
                                  DataCell(Text('${i + 1}')),
                                  DataCell(Text(_dateFmt
                                      .format(rowsWithBalance[i].tx.date))),
                                  DataCell(
                                      Text(rowsWithBalance[i].tx.entryType)),
                                  DataCell(Text(
                                      rowsWithBalance[i].tx.emiNumber != null
                                          ? '#${rowsWithBalance[i].tx.emiNumber}'
                                          : '-')),
                                  DataCell(
                                      Text(rowsWithBalance[i].tx.paymentMode)),
                                  DataCell(Text(rowsWithBalance[i]
                                              .tx
                                              .referenceNo
                                              ?.isNotEmpty ==
                                          true
                                      ? rowsWithBalance[i].tx.referenceNo!
                                      : '-')),
                                  DataCell(Text(
                                    '${rowsWithBalance[i].tx.isDisbursal ? "+" : "-"}${_currencyFmt.format(rowsWithBalance[i].tx.totalAmount)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: rowsWithBalance[i].tx.isDisbursal
                                          ? pm.success
                                          : pm.destructive,
                                    ),
                                  )),
                                  DataCell(Text(_currencyFmt.format(
                                      rowsWithBalance[i].tx.principalAmount))),
                                  DataCell(Text(_currencyFmt.format(
                                      rowsWithBalance[i].tx.interestAmount))),
                                  DataCell(Text(_currencyFmt.format(
                                      rowsWithBalance[i].tx.otherCharges))),
                                  DataCell(Text(
                                    _currencyFmt
                                        .format(rowsWithBalance[i].balance),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  )),
                                  DataCell(Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(LucideIcons.pencil,
                                            size: 15),
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _openDebitDialog(
                                            acc, rowsWithBalance[i].tx),
                                      ),
                                      IconButton(
                                        icon: Icon(LucideIcons.trash2,
                                            size: 15, color: pm.destructive),
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _deleteTransaction(
                                            rowsWithBalance[i].tx),
                                      ),
                                    ],
                                  )),
                                ],
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailInfoTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color? highlightColor;
  const _DetailInfoTile({
    required this.label,
    required this.value,
    this.sub,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pm.muted.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pm.border.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: pm.mutedForeground,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: highlightColor ?? pm.foreground,
            ),
          ),
          if (sub != null && sub!.isNotEmpty) ...[
            const SizedBox(height: 1),
            Text(
              sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: highlightColor ?? pm.mutedForeground,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniMetric(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF64748B),
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}

// ── ADD / EDIT LOAN ACCOUNT DIALOG ───────────────────────────────
class _LoanAccountFormDialog extends ConsumerStatefulWidget {
  final PmLoanAccount? editing;
  const _LoanAccountFormDialog({this.editing});

  @override
  ConsumerState<_LoanAccountFormDialog> createState() =>
      _LoanAccountFormDialogState();
}

class _LoanAccountFormDialogState
    extends ConsumerState<_LoanAccountFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _lenderCtrl;
  late final TextEditingController _branchCtrl;
  late final TextEditingController _lanCtrl;
  late final TextEditingController _sanctionedCtrl;
  late final TextEditingController _disbursedCtrl;
  late final TextEditingController _recoveryCtrl;
  late final TextEditingController _firmCtrl;
  late final TextEditingController _submissionCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _statementCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _tenureCtrl;
  late final TextEditingController _emiCtrl;
  late final TextEditingController _dueDayCtrl;
  late final TextEditingController _notesCtrl;

  String _acType = PmLoanTypes.acTypes.first;
  String _loanType = PmLoanTypes.all.first;
  String _rateType = PmLoanTypes.rateTypes.first;
  String _status = PmLoanTypes.statuses.first;
  DateTime? _startDate;
  DateTime? _sanctionDate;
  DateTime? _disbursalDate;
  DateTime? _maturityDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _nameCtrl = TextEditingController(text: e?.accountName ?? '');
    _lenderCtrl = TextEditingController(text: e?.lenderName ?? '');
    _branchCtrl = TextEditingController(text: e?.branch ?? '');
    _lanCtrl = TextEditingController(text: e?.loanAccountNumber ?? '');
    _sanctionedCtrl = TextEditingController(
        text: e != null && e.sanctionedAmount > 0
            ? e.sanctionedAmount.toStringAsFixed(0)
            : '');
    _disbursedCtrl = TextEditingController(
        text: e != null && e.disbursedAmount > 0
            ? e.disbursedAmount.toStringAsFixed(0)
            : '');
    _recoveryCtrl = TextEditingController(
        text: e != null && e.totalRecovery > 0
            ? e.totalRecovery.toStringAsFixed(0)
            : '');
    _firmCtrl = TextEditingController(text: e?.firmName ?? '');
    _submissionCtrl = TextEditingController(text: e?.submissionAtBank ?? '');
    _emailCtrl = TextEditingController(text: e?.emailId ?? '');
    _statementCtrl = TextEditingController(text: e?.statementStatus ?? '');
    _rateCtrl = TextEditingController(
        text: e != null && e.interestRate > 0 ? e.interestRate.toString() : '');
    _tenureCtrl = TextEditingController(
        text: e != null && e.tenureMonths > 0 ? '${e.tenureMonths}' : '');
    _emiCtrl = TextEditingController(
        text: e != null && e.emiAmount > 0
            ? e.emiAmount.toStringAsFixed(0)
            : '');
    _dueDayCtrl =
        TextEditingController(text: e?.dueDay != null ? '${e!.dueDay}' : '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    if (e != null) {
      _acType = e.acType;
      _loanType = e.loanType;
      _rateType = e.rateType;
      _status = e.status;
      _startDate = e.emiStartDate;
      _sanctionDate = e.sanctionDate;
      _disbursalDate = e.disbursalDate;
      _maturityDate = e.maturityDate;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _lenderCtrl.dispose();
    _branchCtrl.dispose();
    _lanCtrl.dispose();
    _sanctionedCtrl.dispose();
    _disbursedCtrl.dispose();
    _recoveryCtrl.dispose();
    _firmCtrl.dispose();
    _submissionCtrl.dispose();
    _emailCtrl.dispose();
    _statementCtrl.dispose();
    _rateCtrl.dispose();
    _tenureCtrl.dispose();
    _emiCtrl.dispose();
    _dueDayCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final company = ref.read(pmActiveCompanyProvider);
      final sanctioned = double.tryParse(_sanctionedCtrl.text.trim()) ?? 0;
      final disbursed = double.tryParse(_disbursedCtrl.text.trim()) ?? sanctioned;
      final data = <String, dynamic>{
        'company_id': company.id,
        'ac_type': _acType,
        'account_name': _nameCtrl.text.trim(),
        'lender_name': _lenderCtrl.text.trim(),
        'branch': _branchCtrl.text.trim().isEmpty ? null : _branchCtrl.text.trim(),
        'loan_account_number':
            _lanCtrl.text.trim().isEmpty ? null : _lanCtrl.text.trim(),
        'loan_type': _loanType,
        'sanctioned_amount': sanctioned,
        'disbursed_amount': disbursed,
        'total_recovery': double.tryParse(_recoveryCtrl.text.trim()) ?? 0,
        'firm_name': _firmCtrl.text.trim().isEmpty ? null : _firmCtrl.text.trim(),
        'submission_at_bank': _submissionCtrl.text.trim().isEmpty
            ? null
            : _submissionCtrl.text.trim(),
        'email_id': _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
        'statement_status': _statementCtrl.text.trim().isEmpty
            ? null
            : _statementCtrl.text.trim(),
        'interest_rate': double.tryParse(_rateCtrl.text.trim()) ?? 0,
        'rate_type': _rateType,
        'tenure_months': int.tryParse(_tenureCtrl.text.trim()) ?? 0,
        'emi_amount': double.tryParse(_emiCtrl.text.trim()) ?? 0,
        'due_day': int.tryParse(_dueDayCtrl.text.trim()),
        'emi_start_date': _startDate?.toIso8601String().split('T').first,
        'sanction_date': _sanctionDate?.toIso8601String().split('T').first,
        'disbursal_date': _disbursalDate?.toIso8601String().split('T').first,
        'maturity_date': _maturityDate?.toIso8601String().split('T').first,
        'status': _status,
        'notes':
            _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      };
      final repo = ref.read(pmLoanRepositoryProvider);
      if (widget.editing != null) {
        await repo.updateAccount(widget.editing!.id, data);
      } else {
        await repo.createAccount(data);
      }
      ref.invalidate(pmLoanAccountsListProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save loan account: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('dd MMM yyyy');
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        widget.editing != null ? 'Edit Loan Account' : 'Add Loan Account',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'CUST_NAME / Account Name *',
                    hintText: 'e.g. PERFECT ENGINEERING',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: PmLoanTypes.acTypes.contains(_acType)
                            ? _acType
                            : PmLoanTypes.acTypes.first,
                        decoration: const InputDecoration(
                          labelText: 'A/C Type',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: PmLoanTypes.acTypes
                            .map((t) =>
                                DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _acType = v ?? _acType),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _firmCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Firm',
                          hintText: 'e.g. Solar / Trading',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _recoveryCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Total Recovery (₹)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email ID',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.calendar, size: 15),
                        label: Text(
                          _startDate != null
                              ? 'Start: ${df.format(_startDate!)}'
                              : 'Start Date',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        onPressed: () async {
                          final p = await showDatePicker(
                            context: context,
                            initialDate: _startDate ?? DateTime.now(),
                            firstDate: DateTime(2005),
                            lastDate: DateTime(2050),
                          );
                          if (p != null) setState(() => _startDate = p);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.calendar, size: 15),
                        label: Text(
                          _sanctionDate != null
                              ? 'Sanction: ${df.format(_sanctionDate!)}'
                              : 'Sanction Date',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        onPressed: () async {
                          final p = await showDatePicker(
                            context: context,
                            initialDate: _sanctionDate ?? DateTime.now(),
                            firstDate: DateTime(2005),
                            lastDate: DateTime(2050),
                          );
                          if (p != null) setState(() => _sanctionDate = p);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _submissionCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Submission at bank',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _statementCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Statement status',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _lenderCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Bank / NBFC Name *',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _branchCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Branch',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _lanCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Loan A/c No. (LAN)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _loanType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Loan Type',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: PmLoanTypes.all
                            .map((t) => DropdownMenuItem(
                                value: t,
                                child: Text(t,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13))))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _loanType = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _sanctionedCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Sanctioned Amount (₹) *',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            (double.tryParse(v?.trim() ?? '') ?? 0) <= 0
                                ? 'Required'
                                : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _disbursedCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Disbursed Amount (₹)',
                          hintText: 'Defaults to sanctioned',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _rateCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Interest Rate (% p.a.)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _rateType,
                        decoration: const InputDecoration(
                          labelText: 'Rate Type',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: PmLoanTypes.rateTypes
                            .map((t) =>
                                DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _rateType = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _tenureCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Tenure (Months)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _emiCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Monthly EMI (₹)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _dueDayCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Due Day (1-31)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.calendar, size: 15),
                        label: Text(
                          _disbursalDate != null
                              ? 'Disbursed: ${df.format(_disbursalDate!)}'
                              : 'Disbursal Date',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _disbursalDate ?? DateTime.now(),
                            firstDate: DateTime(2010),
                            lastDate: DateTime(2045),
                          );
                          if (picked != null) {
                            setState(() => _disbursalDate = picked);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.calendar, size: 15),
                        label: Text(
                          _maturityDate != null
                              ? 'Maturity: ${df.format(_maturityDate!)}'
                              : 'Maturity Date',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _maturityDate ?? DateTime.now(),
                            firstDate: DateTime(2015),
                            lastDate: DateTime(2055),
                          );
                          if (picked != null) {
                            setState(() => _maturityDate = picked);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: PmLoanTypes.statuses
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _status = v);
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes / Collateral (Optional)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save Account'),
        ),
      ],
    );
  }
}

// ── ADD / EDIT DEBIT / REPAYMENT DIALOG ──────────────────────────
class _LoanTransactionDialog extends ConsumerStatefulWidget {
  final PmLoanAccount account;
  final PmLoanTransaction? editing;
  const _LoanTransactionDialog({required this.account, this.editing});

  @override
  ConsumerState<_LoanTransactionDialog> createState() =>
      _LoanTransactionDialogState();
}

class _LoanTransactionDialogState
    extends ConsumerState<_LoanTransactionDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emiNoCtrl;
  late final TextEditingController _principalCtrl;
  late final TextEditingController _interestCtrl;
  late final TextEditingController _chargesCtrl;
  late final TextEditingController _totalCtrl;
  late final TextEditingController _paidFromCtrl;
  late final TextEditingController _refCtrl;
  late final TextEditingController _particularsCtrl;

  DateTime _date = DateTime.now();
  String _entryType = PmLoanTypes.entryTypes.first;
  String _paymentMode = PmLoanTypes.paymentModes.first;
  bool _syncToDailyTx = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _date = e?.date ?? DateTime.now();
    _entryType = e?.entryType ?? PmLoanTypes.entryTypes.first;
    _paymentMode = e?.paymentMode ?? PmLoanTypes.paymentModes.first;
    _emiNoCtrl = TextEditingController(
      text: e?.emiNumber != null
          ? '${e!.emiNumber}'
          : '${widget.account.emisPaid + 1}',
    );
    _principalCtrl = TextEditingController(
      text: e != null && e.principalAmount > 0
          ? e.principalAmount.toStringAsFixed(2)
          : '',
    );
    _interestCtrl = TextEditingController(
      text: e != null && e.interestAmount > 0
          ? e.interestAmount.toStringAsFixed(2)
          : '',
    );
    _chargesCtrl = TextEditingController(
      text: e != null && e.otherCharges > 0
          ? e.otherCharges.toStringAsFixed(2)
          : '',
    );
    _totalCtrl = TextEditingController(
      text: e != null && e.totalAmount > 0
          ? e.totalAmount.toStringAsFixed(2)
          : (widget.account.emiAmount > 0
              ? widget.account.emiAmount.toStringAsFixed(2)
              : ''),
    );
    _paidFromCtrl = TextEditingController(text: e?.paidFromAccount ?? '');
    _refCtrl = TextEditingController(text: e?.referenceNo ?? '');
    _particularsCtrl = TextEditingController(text: e?.particulars ?? '');
  }

  void _recalcTotalFromSplit() {
    final p = double.tryParse(_principalCtrl.text.trim()) ?? 0;
    final i = double.tryParse(_interestCtrl.text.trim()) ?? 0;
    final c = double.tryParse(_chargesCtrl.text.trim()) ?? 0;
    final sum = p + i + c;
    if (sum > 0) {
      _totalCtrl.text = sum.toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _emiNoCtrl.dispose();
    _principalCtrl.dispose();
    _interestCtrl.dispose();
    _chargesCtrl.dispose();
    _totalCtrl.dispose();
    _paidFromCtrl.dispose();
    _refCtrl.dispose();
    _particularsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final isDisbursal = _entryType == 'Disbursal (Credit)';
      final p = isDisbursal
          ? 0.0
          : (double.tryParse(_principalCtrl.text.trim()) ?? 0.0);
      final intr = isDisbursal
          ? 0.0
          : (double.tryParse(_interestCtrl.text.trim()) ?? 0.0);
      final chg = isDisbursal
          ? 0.0
          : (double.tryParse(_chargesCtrl.text.trim()) ?? 0.0);
      final tot = double.tryParse(_totalCtrl.text.trim()) ?? (p + intr + chg);

      final data = <String, dynamic>{
        'loan_account_id': widget.account.id,
        'date': _date.toIso8601String().split('T').first,
        'entry_type': _entryType,
        'emi_number':
            _entryType == 'EMI Payment' ? int.tryParse(_emiNoCtrl.text.trim()) : null,
        'total_amount': tot,
        'principal_amount': p,
        'interest_amount': intr,
        'other_charges': chg,
        'payment_mode': _paymentMode,
        'paid_from_account': _paidFromCtrl.text.trim().isEmpty
            ? null
            : _paidFromCtrl.text.trim(),
        'reference_no':
            _refCtrl.text.trim().isEmpty ? null : _refCtrl.text.trim(),
        'particulars': _particularsCtrl.text.trim().isEmpty
            ? null
            : _particularsCtrl.text.trim(),
      };

      final repo = ref.read(pmLoanRepositoryProvider);
      if (widget.editing != null) {
        await repo.updateTransaction(widget.editing!.id, data);
      } else {
        await repo.addTransaction(data);
        if (_syncToDailyTx && tot > 0) {
          try {
            final company = ref.read(pmActiveCompanyProvider);
            final txRepo = ref.read(pmDailyTransactionsRepositoryProvider);
            final nextSr = await txRepo.getNextSrNo(company.id, _date);
            await txRepo.createTransaction({
              'company_id': company.id,
              'date': _date.toIso8601String().split('T').first,
              'sr_no': nextSr,
              'firm_name': (widget.account.firmName ?? '').trim().isNotEmpty
                  ? widget.account.firmName!.trim()
                  : company.name,
              'party_name': widget.account.accountName,
              'payment_mode': _paymentMode,
              'transaction_name': _entryType,
              'entry_nature': 'Expense',
              'type': isDisbursal ? 'credit' : 'debit',
              'debit_amount': isDisbursal ? 0.0 : tot,
              'credit_amount': isDisbursal ? tot : 0.0,
              'remark': _particularsCtrl.text.trim().isNotEmpty
                  ? _particularsCtrl.text.trim()
                  : '${widget.account.lenderName} loan entry',
            });
            ref.invalidate(pmDailyTransactionsListProvider);
          } catch (_) {}
        }
      }

      // Keep total_recovery synced on the parent loan account for the Excel register
      if (!isDisbursal) {
        try {
          final currentRec = widget.account.totalRecovery > 0
              ? widget.account.totalRecovery
              : widget.account.totalDebited;
          final delta =
              widget.editing != null ? (tot - widget.editing!.totalAmount) : tot;
          final nextRec = (currentRec + delta).clamp(0.0, double.infinity);
          await repo.updateAccount(
              widget.account.id, {'total_recovery': nextRec});
        } catch (_) {}
      }

      ref.invalidate(pmLoanAccountsListProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save entry: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _sectionBox({required String label, required IconData icon, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Icon(icon, size: 14, color: const Color(0xFF1E3A8A)),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDisbursal = _entryType == 'Disbursal (Credit)';
    final acc = widget.account;
    final money = NumberFormat('#,##,##0', 'en_IN');
    final enteredAmt = double.tryParse(_totalCtrl.text.trim()) ?? 0;
    final baseRecovery =
        acc.totalRecovery > 0 ? acc.totalRecovery : acc.totalDebited;
    final previewRecovery = isDisbursal
        ? baseRecovery
        : (baseRecovery +
                (widget.editing != null
                    ? (enteredAmt - widget.editing!.totalAmount)
                    : enteredAmt))
            .clamp(0.0, double.infinity);

    final metaParts = [
      acc.lenderName,
      if ((acc.loanAccountNumber ?? '').trim().isNotEmpty)
        acc.loanAccountNumber!.trim(),
      acc.acType,
      if ((acc.firmName ?? '').trim().isNotEmpty) acc.firmName!.trim(),
    ].join('  •  ');

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 540,
          maxHeight: MediaQuery.sizeOf(context).height * 0.90,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Clean Header Bar
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF1E1B4B),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(LucideIcons.indianRupee,
                          color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.editing != null
                                ? 'Edit Loan Entry'
                                : 'Add Debit / Recovery',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${acc.accountName}  |  $metaParts',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      color: Colors.white70,
                      onPressed:
                          _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(LucideIcons.x, size: 19),
                    ),
                  ],
                ),
              ),

              // Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Live summary strip aligned with Excel columns
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Sanction Amount',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF4338CA),
                                          fontWeight: FontWeight.w600)),
                                  Text(
                                    '₹ ${money.format(acc.sanctionedAmount)}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1E1B4B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Total Recovery (After Save)',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF047857),
                                          fontWeight: FontWeight.w600)),
                                  Text(
                                    '₹ ${money.format(previewRecovery)}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF065F46),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      _sectionBox(
                        label: 'ENTRY DETAILS',
                        icon: LucideIcons.calendar,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12, horizontal: 10),
                                  ),
                                  icon: const Icon(LucideIcons.calendar,
                                      size: 15),
                                  label: Text(
                                      DateFormat('dd MMM yyyy').format(_date)),
                                  onPressed: () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: _date,
                                      firstDate: DateTime(2015),
                                      lastDate: DateTime(2045),
                                    );
                                    if (picked != null) {
                                      setState(() => _date = picked);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _entryType,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Entry Type',
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(),
                                  ),
                                  items: PmLoanTypes.entryTypes
                                      .map((t) => DropdownMenuItem(
                                          value: t,
                                          child: Text(t,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 12.5))))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _entryType = v);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      _sectionBox(
                        label: 'AMOUNT & RECOVERY BREAKDOWN',
                        icon: LucideIcons.calculator,
                        children: [
                          if (!isDisbursal) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _principalCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    onChanged: (_) {
                                      _recalcTotalFromSplit();
                                      setState(() {});
                                    },
                                    decoration: const InputDecoration(
                                      labelText: 'Principal (₹)',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _interestCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    onChanged: (_) {
                                      _recalcTotalFromSplit();
                                      setState(() {});
                                    },
                                    decoration: const InputDecoration(
                                      labelText: 'Interest (₹)',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _chargesCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    onChanged: (_) {
                                      _recalcTotalFromSplit();
                                      setState(() {});
                                    },
                                    decoration: const InputDecoration(
                                      labelText: 'Charges (₹)',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _totalCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Total Amount (₹) *',
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(),
                                  ),
                                  validator: (v) =>
                                      (double.tryParse(v?.trim() ?? '') ?? 0) <=
                                              0
                                          ? 'Required'
                                          : null,
                                ),
                              ),
                              if (_entryType == 'EMI Payment') ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    controller: _emiNoCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'EMI #',
                                      isDense: true,
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      _sectionBox(
                        label: 'PAYMENT & REFERENCE',
                        icon: LucideIcons.landmark,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _paymentMode,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Payment Mode',
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(),
                                  ),
                                  items: PmLoanTypes.paymentModes
                                      .map((m) => DropdownMenuItem(
                                          value: m,
                                          child: Text(m,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 12.5))))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _paymentMode = v);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: _paidFromCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Paid From Bank',
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _refCtrl,
                            decoration: const InputDecoration(
                              labelText: 'UTR / Cheque / Ref No.',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _particularsCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Particulars / Remarks',
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          if (widget.editing == null) ...[
                            const SizedBox(height: 4),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _syncToDailyTx,
                              title: Text(
                                'Also record in Daily Transactions${(acc.firmName ?? '').trim().isNotEmpty ? ' (${acc.firmName})' : ''}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              onChanged: (v) =>
                                  setState(() => _syncToDailyTx = v == true),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Sticky Footer Bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed:
                          _saving ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF1E1B4B),
                      ),
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(LucideIcons.check, size: 16),
                      label: Text(_saving ? 'Saving...' : 'Save Entry'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
