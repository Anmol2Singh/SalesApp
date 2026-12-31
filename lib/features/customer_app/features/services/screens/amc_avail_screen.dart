import 'dart:convert';
import 'package:salesapp/features/customer_app/data/repositories/amc_checkout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:salesapp/core/providers/supabase_provider.dart';
import 'package:salesapp/features/customer_app/core/theme/app_theme.dart';
import 'package:salesapp/features/customer_app/data/providers/app_providers.dart';
import 'package:salesapp/features/admin/screens/amc_management_screen.dart';
import 'package:salesapp/core/services/payment_service.dart';

class AmcAvailScreen extends ConsumerStatefulWidget {
  final String? initialProductId;
  final String? mode; // 'extend' or 'upgrade'
  const AmcAvailScreen({super.key, this.initialProductId, this.mode});

  @override
  ConsumerState<AmcAvailScreen> createState() => _AmcAvailScreenState();
}

class _AmcAvailScreenState extends ConsumerState<AmcAvailScreen> {
  String? _selectedProductId;
  String? _selectedProductName;
  int _durationYears = 1;
  int _visitsPerYear = 2; // Default fallback
  DateTime _startDate = DateTime.now();
  late DateTime _endDate;
  final TextEditingController _notesController = TextEditingController();
  bool _isSubmitting = false;
  bool _plansVerified = false;

  List<AmcPlanItem> _plans = [];
  AmcPlanItem? _selectedPlan;
  String? _promoHeadline;
  String? _promoSubtext;

  final List<Map<String, dynamic>> _standardCatalog = [
    {
      'id': 'prod_solar_200l',
      'name': 'IZYHEAT Solar Water Heater 200L',
      'model': 'IZY-SWH-200'
    },
    {
      'id': 'prod_heatpump_300l',
      'name': 'IZYHEAT Commercial Heat Pump 300L',
      'model': 'IZY-HP-300'
    },
    {
      'id': 'prod_hybrid_500l',
      'name': 'IZYHEAT Hybrid Solar Boiler 500L',
      'model': 'IZY-BOIL-500'
    },
    {
      'id': 'prod_solar_inverter',
      'name': 'IZYHEAT Smart Solar Inverter 5kVA',
      'model': 'IZY-INV-5K'
    },
  ];

  @override
  void initState() {
    super.initState();
    _selectedProductId = widget.initialProductId;
    _recalculateEndDate();
    _loadAmcPlans();
  }

  Future<void> _loadAmcPlans() async {
    // 1. Try local cache
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString('cached_amc_plans');
      if (cached != null && cached.isNotEmpty) {
        final list = (jsonDecode(cached) as List)
            .map((e) =>
                AmcPlanItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .where((p) => p.isActive)
            .toList();
        if (list.isNotEmpty && mounted) {
          setState(() {
            _plans = list;
            _selectedPlan = list.first;
            _visitsPerYear = _selectedPlan!.visitsPerYear;
          });
        }
      }
      _promoHeadline = prefs.getString('amc_promo_headline');
      _promoSubtext = prefs.getString('amc_promo_subtext');
    } catch (_) {}

    // 2. Fetch from Supabase amc_plans
    try {
      final supabase = ref.read(supabaseClientProvider);
      final res = await supabase
          .from('amc_plans')
          .select()
          .eq('is_active', true)
          .order('sort_order', ascending: true);

      if (res.isNotEmpty) {
        final loaded = (res as List)
            .map((e) =>
                AmcPlanItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        if (mounted && loaded.isNotEmpty) {
          setState(() {
            _plans = loaded;
            _selectedPlan =
                loaded.where((p) => p.id == _selectedPlan?.id).firstOrNull ??
                    (widget.mode == 'upgrade' ? loaded.last : loaded.first);
            _visitsPerYear = _selectedPlan!.visitsPerYear;
            _plansVerified = true;
          });
        }
      }
    } catch (_) {}

    // 3. Fallback defaults if still empty
    if (_plans.isEmpty) {
      final defaults = [
        AmcPlanItem(
          id: 'std_plan',
          planCode: 'standard',
          title: 'Standard',
          description: 'Essential preventive servicing',
          visitsPerYear: 2,
          ratePerYear: 4999.0,
          sparePartsDiscountEnabled: true,
          sparePartsDiscountPercentage: 15.0,
          isActive: true,
          sortOrder: 1,
        ),
        AmcPlanItem(
          id: 'comp_plan',
          planCode: 'comprehensive',
          title: 'Comprehensive',
          description: 'Quarterly checkups & prioritized breakdown support',
          visitsPerYear: 4,
          ratePerYear: 8999.0,
          sparePartsDiscountEnabled: true,
          sparePartsDiscountPercentage: 20.0,
          badge: 'POPULAR',
          isActive: true,
          sortOrder: 2,
        ),
      ];
      if (mounted) {
        setState(() {
          _plans = defaults;
          if (widget.mode == 'upgrade' && defaults.length > 1) {
            _selectedPlan = defaults.last;
          } else {
            _selectedPlan = defaults.first;
          }
          _visitsPerYear = _selectedPlan!.visitsPerYear;
        });
      }
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  void _recalculateEndDate() {
    _endDate = DateTime(
      _startDate.year + _durationYears,
      _startDate.month,
      _startDate.day,
    );
  }

  int get _ratePerYear =>
      (_selectedPlan?.ratePerYear ?? (_visitsPerYear == 2 ? 4999 : 8999))
          .toInt();
  int get _totalAmount => _ratePerYear * _durationYears;
  int get _totalVisits =>
      (_selectedPlan?.visitsPerYear ?? _visitsPerYear) * _durationYears;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = isDark ? AppColors.bgPrimary : AppColors.bgPrimaryLight;
    final cardBg = isDark ? AppColors.bgSecondary : Colors.white;
    final borderCol =
        isDark ? AppColors.borderColor : AppColors.borderColorLight;
    final textPrimary = isDark ? Colors.white : AppColors.textPrimaryLight;
    final textSecondary =
        isDark ? AppColors.textSecondary : AppColors.textSecondaryLight;
    final dateFormat = DateFormat('dd MMM yyyy');

    final productsAsync = ref.watch(productsProvider);
    final userPurchasedProducts = productsAsync.value ?? [];

    final availableItemIds = userPurchasedProducts.isNotEmpty
        ? userPurchasedProducts.map((p) => p.productId).toSet()
        : _standardCatalog.map((c) => c['id'] as String).toSet();

    final owner = ref.watch(authStateProvider).valueOrNull;
    if (owner != null && !_isSubmitting && !productsAsync.isLoading) {
      if (!availableItemIds.contains(_selectedProductId)) {
        _selectedProductId = availableItemIds.first;
      }
      _selectedProductName = userPurchasedProducts
              .where((p) => p.productId == _selectedProductId)
              .firstOrNull
              ?.productName ??
          _standardCatalog
              .where((p) => p['id'] == _selectedProductId)
              .firstOrNull?['name'] as String?;
    }
    final selected = userPurchasedProducts
        .where((p) => p.productId == _selectedProductId)
        .firstOrNull;
    final awaitingSetup = selected?.amcStatus == 'pending';
    final canPay = selected != null &&
        RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(selected.productId) &&
        _plansVerified &&
        _ratePerYear > 0 &&
        owner != null &&
        owner == ref.read(supabaseClientProvider).auth.currentUser?.id &&
        PaymentService().isConfigured;

    return PopScope(
        canPop: !_isSubmitting,
        child: Scaffold(
          backgroundColor: scaffoldBg,
          appBar: AppBar(
            backgroundColor: const Color(0xFF1E1B4B),
            elevation: 0,
            foregroundColor: Colors.white,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded,
                  color: Colors.white, size: 20),
              onPressed: _isSubmitting ? null : () => context.pop(),
            ),
            title: Text(
              widget.mode == 'extend'
                  ? 'Extend AMC Coverage'
                  : (widget.mode == 'upgrade'
                      ? 'Upgrade AMC Plan'
                      : 'Avail Annual Maintenance (AMC)'),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: Colors.white,
              ),
            ),
            centerTitle: true,
          ),
          body: AbsorbPointer(
              absorbing: _isSubmitting,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Hero Banner
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.primary.withOpacity(0.85),
                            const Color(0xFF6D28D9),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withOpacity(0.25),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.verified_user,
                                color: Colors.white, size: 32),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _promoHeadline ?? 'IZYHEAT Care Protection',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _promoSubtext ??
                                      'Enjoy worry-free performance with certified preventative visits and free complaint servicing.',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 1. Product Selection
                    Text(
                      '1. Select Covered Product',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 4),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderCol),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: availableItemIds.contains(_selectedProductId)
                              ? _selectedProductId
                              : availableItemIds.firstOrNull,
                          isExpanded: true,
                          dropdownColor: cardBg,
                          icon: const Icon(Icons.arrow_drop_down,
                              color: AppColors.primary),
                          items: [
                            if (userPurchasedProducts.isNotEmpty)
                              ...userPurchasedProducts
                                  .map((p) => DropdownMenuItem(
                                        value: p.productId,
                                        child: Text(
                                          '${p.productName} (${p.modelNumber.isNotEmpty ? p.modelNumber : 'Registered System'})',
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 14,
                                            color: textPrimary,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                            else
                              ..._standardCatalog.map((c) => DropdownMenuItem(
                                    value: c['id'] as String,
                                    child: Text(
                                      '${c['name']} (${c['model']})',
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 14,
                                        color: textPrimary,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  )),
                          ],
                          onChanged: (val) {
                            if (val == null) return;
                            setState(() {
                              _selectedProductId = val;
                              if (userPurchasedProducts.isNotEmpty) {
                                final match = userPurchasedProducts
                                    .where((p) => p.productId == val)
                                    .firstOrNull;
                                _selectedProductName =
                                    match?.productName ?? val;
                              } else {
                                final match = _standardCatalog
                                    .where((c) => c['id'] == val)
                                    .firstOrNull;
                                _selectedProductName =
                                    match?['name'] as String? ?? val;
                              }
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // 2. Contract Duration
                    Text(
                      '2. AMC Duration (Years)',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [1, 2, 3, 5].map((years) {
                        final isSelected = _durationYears == years;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _durationYears = years;
                                  _recalculateEndDate();
                                });
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color:
                                      isSelected ? AppColors.primary : cardBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isSelected
                                        ? AppColors.primary
                                        : borderCol,
                                    width: isSelected ? 2 : 1,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '$years ${years == 1 ? 'Year' : 'Years'}',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w600,
                                    color:
                                        isSelected ? Colors.white : textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),

                    // 3. Maintenance Visits per Year & AMC Plans
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          '3. Preventive Visits & Plan Options',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                        if (_selectedPlan != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${_selectedPlan!.title} Selected',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isNarrow = constraints.maxWidth < 360;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: _plans.map((plan) {
                            final isSelected = _selectedPlan?.id == plan.id;
                            final cardWidth = isNarrow
                                ? constraints.maxWidth
                                : (_plans.length == 1
                                    ? constraints.maxWidth
                                    : (_plans.length == 2
                                        ? (constraints.maxWidth - 10) / 2
                                        : (constraints.maxWidth > 500
                                            ? (constraints.maxWidth - 20) / 3
                                            : (constraints.maxWidth - 10) /
                                                2)));
                            return SizedBox(
                              width: cardWidth,
                              child: _buildPlanCard(
                                plan: plan,
                                isSelected: isSelected,
                                onTap: () {
                                  setState(() {
                                    _selectedPlan = plan;
                                    _visitsPerYear = plan.visitsPerYear;
                                  });
                                },
                                cardBg: cardBg,
                                borderCol: borderCol,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 20),

                    // 4. Contract Schedule Dates
                    Text(
                      '4. Contract Coverage Dates',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _startDate,
                                firstDate: DateTime.now()
                                    .subtract(const Duration(days: 30)),
                                lastDate: DateTime.now()
                                    .add(const Duration(days: 90)),
                              );
                              if (mounted && picked != null) {
                                setState(() {
                                  _startDate = picked;
                                  _recalculateEndDate();
                                });
                              }
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: borderCol),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Start Date',
                                      style: TextStyle(
                                          fontSize: 11, color: textSecondary)),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      const Icon(Icons.calendar_today,
                                          size: 14, color: AppColors.primary),
                                      const SizedBox(width: 6),
                                      Flexible(
                                          child: Text(
                                        dateFormat.format(_startDate),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: textPrimary),
                                      )),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: borderCol),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('End Date (Auto)',
                                    style: TextStyle(
                                        fontSize: 11, color: textSecondary)),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    const Icon(Icons.event_available,
                                        size: 14, color: Colors.green),
                                    const SizedBox(width: 6),
                                    Flexible(
                                        child: Text(
                                      dateFormat.format(_endDate),
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: textPrimary),
                                    )),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // 5. Pricing Summary Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: AppColors.primary.withOpacity(0.3)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                'Total Computed Plan',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: textPrimary,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.green.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '$_totalVisits Visits Included',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    color: Colors.green,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          _buildSummaryRow(
                              'Base Plan Rate',
                              '₹${NumberFormat('#,##,###').format(_ratePerYear)} / year',
                              textSecondary,
                              textPrimary),
                          const SizedBox(height: 6),
                          _buildSummaryRow(
                              'Selected Plan',
                              '${_selectedPlan?.title ?? 'Standard'} Plan',
                              textSecondary,
                              textPrimary),
                          const SizedBox(height: 6),
                          _buildSummaryRow(
                              'Contract Term',
                              '$_durationYears ${_durationYears == 1 ? 'Year' : 'Years'}',
                              textSecondary,
                              textPrimary),
                          const SizedBox(height: 6),
                          _buildSummaryRow(
                              'Preventive Visits',
                              '$_totalVisits Free Service Visits',
                              textSecondary,
                              textPrimary),
                          const SizedBox(height: 6),
                          _buildSummaryRow(
                            'Spare Parts Discount',
                            _selectedPlan?.sparePartsDiscountEnabled == true
                                ? '${_selectedPlan!.sparePartsDiscountPercentage.toInt()}% Off all replacement parts'
                                : 'No discount on spare parts',
                            textSecondary,
                            _selectedPlan?.sparePartsDiscountEnabled == true
                                ? Colors.green
                                : textSecondary,
                          ),
                          if (_selectedPlan?.offerText != null &&
                              _selectedPlan!.offerText!.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            _buildSummaryRow(
                                'Special Offer',
                                _selectedPlan!.offerText!.trim(),
                                textSecondary,
                                AppColors.accent),
                          ],
                          const Divider(height: 20),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                'Total Payable',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: textPrimary,
                                ),
                              ),
                              Text(
                                '₹${NumberFormat('#,##,###').format(_totalAmount)}',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Submit / Pay Button
                    ElevatedButton(
                      onPressed: _isSubmitting ||
                              productsAsync.isLoading ||
                              owner == null ||
                              _selectedPlan == null ||
                              awaitingSetup
                          ? null
                          : () => _handleAvailAmcSubmit(canPay: canPay),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        elevation: 2,
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : Text(
                              awaitingSetup
                                  ? 'AMC setup pending'
                                  : canPay
                                      ? 'Pay & Avail AMC (₹${NumberFormat('#,##,###').format(_totalAmount)})'
                                      : 'Request AMC from staff',
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        awaitingSetup
                            ? 'Your request is awaiting activation.'
                            : canPay
                                ? 'Activation follows staff approval.'
                                : 'Our team will confirm eligibility and pricing before payment.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          color: textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              )),
        ));
  }

  Widget _buildPlanCard({
    required AmcPlanItem plan,
    required bool isSelected,
    required VoidCallback onTap,
    required Color cardBg,
    required Color borderCol,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.primary : borderCol,
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.primary.withOpacity(0.15),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    plan.title,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? AppColors.primary : textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (plan.badge != null && plan.badge!.trim().isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      plan.badge!.trim().toUpperCase(),
                      style: const TextStyle(
                          fontSize: 8,
                          color: Colors.white,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${plan.visitsPerYear} Visits / Yr',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '₹${NumberFormat('#,##,###').format(plan.ratePerYear)}/yr',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            if (plan.sparePartsDiscountEnabled)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${plan.sparePartsDiscountPercentage.toInt()}% Parts Off',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.green,
                  ),
                ),
              )
            else
              Text(
                'Standard Parts',
                style: TextStyle(fontSize: 10, color: textSecondary),
              ),
            if (plan.offerText != null &&
                plan.offerText!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '★ ${plan.offerText!.trim()}',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryRow(
      String label, String value, Color labelColor, Color valueColor) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
            child:
                Text(label, style: TextStyle(fontSize: 13, color: labelColor))),
        const SizedBox(width: 8),
        Expanded(
            child: Text(value,
                textAlign: TextAlign.end,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: valueColor))),
      ],
    );
  }

  Future<void> _handleAvailAmcSubmit({required bool canPay}) async {
    if (_isSubmitting || _selectedPlan == null || _selectedProductId == null) {
      return;
    }
    final owner = ref.read(authStateProvider).valueOrNull;
    if (owner == null) return;
    final plan = _selectedPlan!;
    final productId = _selectedProductId!;
    final productName = _selectedProductName ?? 'Registered system';
    final amount = _totalAmount;
    final visits = _totalVisits;
    final description =
        '$_durationYears-year ${plan.title} AMC for $productName';
    final notes = _notesController.text.trim();
    final supabase = ref.read(supabaseClientProvider);
    setState(() => _isSubmitting = true);
    String? payment;
    try {
      if (!canPay) {
        await ref.read(customerRepositoryProvider).requestAmc(
              packageTitle:
                  notes.isEmpty ? description : '$description ($notes)',
              productId: productId,
            );
        if (!mounted) return;
        ref.invalidate(activityLogsProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('AMC request sent to the team. No payment taken.')),
        );
        if (context.canPop()) context.pop();
        return;
      }

      final checkout =
          AmcCheckout(supabase, owner: owner, pipelineId: productId);
      final previous = await checkout.pendingPayment();
      if (!mounted) return;
      if (previous != null) {
        await _showReceipt(previous, null);
        return;
      }
      // The portal product ID identifies a sale. The contract needs both the
      // sale ID and the actual catalog ID from that same sale.
      final sale = await supabase
          .from('sales_pipelines')
          .select('customer_id, product_id')
          .eq('id', productId)
          .single();
      if (!mounted) return;
      final customerId = sale['customer_id'] as String?;
      final catalogId = sale['product_id'] as String?;
      if (customerId == null ||
          catalogId == null ||
          ref.read(authStateProvider).valueOrNull != owner ||
          supabase.auth.currentUser?.id != owner) {
        throw StateError('Unconfirmed purchase');
      }
      final pending = await supabase
          .from('amc_contracts')
          .select('id')
          .eq('customer_id', customerId)
          .eq('pipeline_id', productId)
          .eq('status', 'pending_setup')
          .limit(1);
      if (!mounted) return;
      if (ref.read(authStateProvider).valueOrNull != owner ||
          supabase.auth.currentUser?.id != owner) {
        return;
      }
      if (pending.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'An AMC request is already pending. Please contact support before paying again.')),
        );
        return;
      }
      payment = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: Colors.transparent,
        builder: (ctx) =>
            _PaymentSimulationSheet(amount: amount, productName: productName),
      );
      if (payment == null) return;
      if (AmcCheckout.isDemo(payment)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Test payment only. No contract was created.')),
          );
        }
        return;
      }
      final discount = plan.sparePartsDiscountEnabled
          ? '${plan.sparePartsDiscountPercentage}%'
          : 'None';
      final amcNumber = await checkout.record(
        payment: payment,
        customerId: customerId,
        catalogProductId: catalogId,
        amount: amount,
        plan: description,
        startDate: _startDate.toIso8601String().split('T').first,
        endDate: _endDate.toIso8601String().split('T').first,
        visits: visits,
        terms: '$visits visits. Parts discount: $discount. $notes',
      );

      if (supabase.auth.currentUser?.id == owner) {
        try {
          final staff =
              await supabase.from('profiles').select('id, roles, role');
          const roles = {'admin', 'manager', 'sales_head', 'service_head'};
          final ids = <String>{};
          for (final person in staff) {
            final assigned = [
              person['role'],
              if (person['roles'] is List) ...person['roles']
            ];
            if (assigned
                .any((role) => roles.contains(role.toString().toLowerCase()))) {
              ids.add(person['id'] as String);
            }
          }
          if (ids.isNotEmpty) {
            await supabase.from('notifications').insert([
              for (final id in ids)
                {
                  'user_id': id,
                  'title': amcNumber == null
                      ? 'AMC payment needs review'
                      : 'New AMC booking',
                  'body': '$description (₹$amount). Customer $customerId. Payment reference $payment. '
                      '${amcNumber == null ? "Booking unconfirmed." : "Contract $amcNumber pending setup."}',
                  'type': 'amc_contract_booking',
                  'created_at': DateTime.now().toUtc().toIso8601String(),
                },
            ]);
          }
        } catch (_) {
          // The payment receipt remains available even if notifications fail.
        }
      }
      if (!mounted) return;
      ref.invalidate(productsProvider);
      ref.invalidate(productDetailProvider(productId));
      ref.invalidate(activityLogsProvider);
      await _showReceipt(payment, amcNumber);
    } catch (_) {
      if (!mounted) return;
      if (payment != null) {
        await _showReceipt(payment, null);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Could not confirm this AMC request. Check your connection or contact support.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showReceipt(String payment, String? number) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(number == null
            ? 'AMC booking needs review'
            : 'AMC request received'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (number != null) ...[
              SelectableText('Contract $number'),
              const Text('Activation is pending staff approval.'),
            ] else
              const Text(
                  'Your booking is unconfirmed. Do not pay again. Save this reference and contact support.'),
            const SizedBox(height: 12),
            SelectableText('Payment reference $payment'),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
    if (mounted && context.canPop()) context.pop();
  }
}

class _PaymentSimulationSheet extends StatefulWidget {
  final int amount;
  final String productName;

  const _PaymentSimulationSheet({
    required this.amount,
    required this.productName,
  });

  @override
  State<_PaymentSimulationSheet> createState() =>
      _PaymentSimulationSheetState();
}

class _PaymentSimulationSheetState extends State<_PaymentSimulationSheet> {
  String _selectedPaymentMethod = 'UPI';
  bool _isProcessing = false;

  @override
  Widget build(BuildContext context) {
    final formattedAmount = NumberFormat('#,##,###').format(widget.amount);

    return PopScope(
        canPop: !_isProcessing,
        child: SingleChildScrollView(
            child: Container(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.payment,
                            color: AppColors.primary, size: 20),
                      ),
                      const SizedBox(width: 10),
                      const Flexible(
                          child: Text(
                        'Checkout & Payment',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimaryLight,
                        ),
                      )),
                    ],
                  )),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.grey),
                    onPressed:
                        _isProcessing ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.productName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          const SizedBox(height: 2),
                          const Text('Annual Maintenance Contract',
                              style:
                                  TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    Text(
                      '₹$formattedAmount',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('Select Payment Method',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 8),
              _buildMethodOption('UPI', 'Google Pay, PhonePe, Paytm, UPI ID',
                  Icons.qr_code_scanner),
              const SizedBox(height: 6),
              _buildMethodOption(
                  'Card', 'Credit or Debit Card', Icons.credit_card),
              const SizedBox(height: 6),
              _buildMethodOption('NetBanking', 'HDFC, SBI, ICICI, Axis & more',
                  Icons.account_balance),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _isProcessing
                    ? null
                    : () async {
                        setState(() => _isProcessing = true);
                        try {
                          await PaymentService().startPayment(
                            context,
                            amountInRupees: widget.amount.toDouble(),
                            description: 'AMC: ${widget.productName}',
                            onSuccess: (paymentId, orderId) {
                              if (mounted) {
                                setState(() => _isProcessing = false);
                                Navigator.pop(context, paymentId);
                              }
                            },
                            onFailure: (code, message) {
                              if (mounted) {
                                setState(() => _isProcessing = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Payment Failed/Cancelled: $message')),
                                );
                              }
                            },
                          );
                        } catch (_) {
                          if (context.mounted) {
                            setState(() => _isProcessing = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'Checkout interrupted. Check payment status before retrying.')),
                            );
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _isProcessing
                    ? const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          ),
                          SizedBox(width: 12),
                          Flexible(
                              child: Text('Connecting Gateway...',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white))),
                        ],
                      )
                    : Text(
                        'Pay ₹$formattedAmount',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Colors.white),
                      ),
              ),
            ],
          ),
        )));
  }

  Widget _buildMethodOption(String id, String subtitle, IconData icon) {
    final isSelected = _selectedPaymentMethod == id;
    return InkWell(
      onTap: () => setState(() => _selectedPaymentMethod = id),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color:
              isSelected ? AppColors.primary.withOpacity(0.06) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon,
                color: isSelected ? AppColors.primary : Colors.grey, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(id,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color:
                              isSelected ? AppColors.primary : Colors.black87)),
                  Text(subtitle,
                      style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
            Radio<String>(
              value: id,
              groupValue: _selectedPaymentMethod,
              activeColor: AppColors.primary,
              onChanged: (val) => setState(() => _selectedPaymentMethod = val!),
            ),
          ],
        ),
      ),
    );
  }
}
