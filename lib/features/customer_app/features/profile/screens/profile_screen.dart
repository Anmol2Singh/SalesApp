import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:salesapp/features/customer_app/core/theme/app_theme.dart';
import 'package:salesapp/features/customer_app/data/providers/app_providers.dart';
import 'package:salesapp/features/customer_app/shared/widgets/glass_card.dart';
import 'package:salesapp/features/customer_app/shared/widgets/toast_service.dart';
import 'package:salesapp/core/providers/theme_provider.dart';
import 'package:salesapp/core/providers/supabase_provider.dart';
import 'package:salesapp/core/services/customer_contact_check.dart';
import 'package:salesapp/features/customer_app/features/services/screens/amc_avail_screen.dart';
import 'package:salesapp/core/widgets/logout_helper.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _pushNotifications = true;
  bool _smsAlerts = true;
  bool _emailAlerts = false;
  bool _savingPreferences = false;
  bool _hasCheckedDirectAmc = false;
  bool _directAmcActive = false;
  String? _directAmcNumber;
  DateTime? _directAmcEndDate;

  String? _profileUid;

  Future<void> _checkDirectAmc(String? phone, String? email) async {
    if (_hasCheckedDirectAmc ||
        ((phone ?? '').isEmpty && (email ?? '').isEmpty)) return;
    _hasCheckedDirectAmc = true;
    final uid = _profileUid;
    try {
      final supabase = ref.read(supabaseClientProvider);
      final customer = await findExistingCustomer(
        supabase,
        phone: phone ?? '',
        email: email ?? '',
      );
      if (customer == null || !mounted || uid != _profileUid) return;
      final contracts = await supabase
          .from('amc_contracts')
          .select('amc_number, status, start_date, end_date')
          .eq('customer_id', customer['id'])
          .order('created_at', ascending: false);
      for (final c in (contracts as List? ?? [])) {
        final status = (c['status'] as String? ?? '').toLowerCase();
        if (status == 'active' ||
            status == 'expiring_soon' ||
            status == 'approved') {
          final startDate =
              DateTime.tryParse(c['start_date']?.toString() ?? '');
          final endDate = DateTime.tryParse(c['end_date']?.toString() ?? '');
          final today = DateUtils.dateOnly(DateTime.now());
          if ((startDate != null &&
                  DateUtils.dateOnly(startDate).isAfter(today)) ||
              (endDate != null &&
                  DateUtils.dateOnly(endDate).isBefore(today))) {
            continue;
          }
          if (mounted && uid == _profileUid) {
            setState(() {
              _directAmcActive = true;
              _directAmcNumber = c['amc_number'] as String?;
              final ed = c['end_date'] as String?;
              if (ed != null) _directAmcEndDate = DateTime.tryParse(ed);
            });
          }
          break;
        }
      }
    } catch (_) {}
  }

  void _showLogoutDialog() {
    confirmAndSignOut(context, ref);
  }

  Future<void> _savePreferences(String uid,
      {String? displayName, List<String>? addresses}) async {
    if (_savingPreferences || uid != _profileUid) return;
    setState(() => _savingPreferences = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = addresses != null
          ? await prefs.setStringList('customer_addresses_$uid', addresses)
          : await prefs.setString('customer_display_name_$uid', displayName!);
      if (!mounted || uid != _profileUid) return;
      if (!saved) throw StateError('Save failed');
      ref.invalidate(userProfileProvider);
      ToastService.show(context, 'Saved on this device.',
          type: ToastType.success);
    } catch (_) {
      if (mounted) {
        ToastService.show(context, 'Could not save. Please try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _savingPreferences = false);
    }
  }

  Future<void> _editPreference(
      {String? name, List<String>? addresses, int? index}) async {
    final uid = _profileUid;
    if (uid == null || _savingPreferences) return;
    final isName = name != null;
    String value = name ?? (index == null ? '' : addresses![index]);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(isName
            ? 'Edit display name'
            : (index == null ? 'Add saved address' : 'Edit saved address')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'Saved for this account on this device. Your billing details stay unchanged.'),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: value,
              autofocus: true,
              maxLines: isName ? 1 : 4,
              decoration: InputDecoration(
                  labelText: isName ? 'Display name' : 'Address'),
              onChanged: (text) => value = text,
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (value.trim().isNotEmpty) Navigator.pop(ctx, value.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (isName) {
      await _savePreferences(uid, displayName: result);
    } else {
      final updated = [...addresses!];
      if (index == null) {
        updated.add(result);
      } else {
        updated[index] = result;
      }
      await _savePreferences(uid, addresses: updated);
    }
  }

  Future<void> _deleteAddress(List<String> addresses, int index) async {
    final uid = _profileUid;
    if (uid == null || _savingPreferences) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Remove saved address from this device?'),
        content: Text(addresses[index]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await _savePreferences(uid, addresses: [...addresses]..removeAt(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);
    final uid = ref.watch(authStateProvider).valueOrNull;
    if (_profileUid != uid) {
      _profileUid = uid;
      _hasCheckedDirectAmc = false;
      _directAmcActive = false;
      _directAmcNumber = null;
      _directAmcEndDate = null;
    }
    final productsAsync = ref.watch(productsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : AppColors.textPrimaryLight;

    return Scaffold(
      backgroundColor: isDark ? AppColors.bgPrimary : AppColors.bgPrimaryLight,
      appBar: AppBar(
        title: const Text(
          'My Profile',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => context.go('/customer/dashboard'),
        ),
      ),
      body: profileAsync.when(
        data: (profile) {
          final name = profile['displayName'] ?? profile['name'] ?? 'Customer';
          final email = profile['email'] ?? '';
          final phone = profile['phone'] ?? '';

          final addresses = (profile['savedAddresses'] as List?)
                  ?.whereType<String>()
                  .toList() ??
              <String>[];
          _checkDirectAmc(phone, email);

          return SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Profile Header
                GlassCard(
                  padding: const EdgeInsets.all(20),
                  borderRadius: 20,
                  child: Row(
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.3),
                            width: 2,
                          ),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF8B5CF6), Color(0xFF06B6D4)],
                          ),
                        ),
                        child: Center(
                          child: Text(
                            name.isNotEmpty ? name[0].toUpperCase() : 'C',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              phone,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              email,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.edit_outlined,
                          color: AppColors.accent,
                        ),
                        tooltip: 'Edit display name',
                        onPressed: _savingPreferences
                            ? null
                            : () => _editPreference(name: name),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Active AMC Card
                productsAsync.when(
                  data: (products) {
                    final amcProducts =
                        products.where((p) => p.amcStatus == 'active').toList();
                    final hasAmc = amcProducts.isNotEmpty || _directAmcActive;
                    return GlassCard(
                      padding: const EdgeInsets.all(18),
                      borderRadius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: (hasAmc
                                          ? const Color(0xFF10B981)
                                          : Colors.amber)
                                      .withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  hasAmc
                                      ? Icons.verified_user
                                      : Icons.shield_outlined,
                                  color: hasAmc
                                      ? const Color(0xFF10B981)
                                      : Colors.amber,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      hasAmc
                                          ? 'Active AMC Protection'
                                          : 'Annual Maintenance Contract',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: textColor,
                                      ),
                                    ),
                                    Text(
                                      hasAmc
                                          ? (amcProducts.isNotEmpty
                                              ? 'Contract ${amcProducts.first.serialNumber}'
                                              : (_directAmcNumber != null
                                                  ? 'Contract $_directAmcNumber'
                                                  : 'Active Maintenance Contract'))
                                          : 'No active maintenance contract',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: (hasAmc
                                          ? const Color(0xFF10B981)
                                          : Colors.grey)
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  hasAmc ? 'ACTIVE' : 'NONE',
                                  style: TextStyle(
                                    color: hasAmc
                                        ? const Color(0xFF10B981)
                                        : Colors.grey,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (hasAmc) ...[
                            const SizedBox(height: 12),
                            const Divider(height: 1),
                            const SizedBox(height: 10),
                            if (amcProducts.isNotEmpty)
                              ...amcProducts.map((p) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 4.0),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(p.productName,
                                            style: TextStyle(
                                                color: textColor,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13)),
                                        Text(
                                          p.amcExpiryDate != null
                                              ? 'Valid until ${DateFormat('dd MMM yyyy').format(p.amcExpiryDate!)}'
                                              : 'Active Contract',
                                          style: const TextStyle(
                                              color: Color(0xFF10B981),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ))
                            else if (_directAmcEndDate != null)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4.0),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('Active Protection Plan',
                                        style: TextStyle(
                                            color: textColor,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13)),
                                    Text(
                                      'Valid until ${DateFormat('dd MMM yyyy').format(_directAmcEndDate!)}',
                                      style: const TextStyle(
                                          color: Color(0xFF10B981),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  vertical: 11, horizontal: 16),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.3)),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.check_circle,
                                      color: Color(0xFF10B981), size: 18),
                                  SizedBox(width: 8),
                                  Text(
                                    'AMC Activated',
                                    style: TextStyle(
                                      color: Color(0xFF10B981),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ] else ...[
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.accent,
                                  foregroundColor: Colors.white,
                                  elevation: 1,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10)),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                ),
                                icon:
                                    const Icon(Icons.shield_outlined, size: 18),
                                label: const Text(
                                  'Avail AMC Contract',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14),
                                ),
                                onPressed: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                        builder: (_) => const AmcAvailScreen()),
                                  );
                                  if (!mounted) return;
                                  _hasCheckedDirectAmc = false;
                                  ref.invalidate(productsProvider);
                                  final p = ref.read(userProfileProvider).value;
                                  if (p != null) {
                                    _checkDirectAmc(p['phone'], p['email']);
                                  }
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),

                const SizedBox(height: 24),

                // 2. Saved Addresses
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Saved Addresses',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.add_circle_outline,
                        color: AppColors.accent,
                      ),
                      tooltip: 'Add saved address',
                      onPressed: _savingPreferences
                          ? null
                          : () => _editPreference(addresses: addresses),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (addresses.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0),
                    child: Text(
                      'No saved addresses. Tap (+) to add.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  )
                else
                  ...List.generate(addresses.length, (idx) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10.0),
                      child: GlassCard(
                        padding: const EdgeInsets.all(14),
                        borderRadius: 14,
                        child: Row(
                          children: [
                            const Icon(
                              Icons.location_on_outlined,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                addresses[idx],
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                idx == 0 ? Icons.star : Icons.star_border,
                                color: idx == 0
                                    ? AppColors.accent
                                    : AppColors.textSecondary,
                                size: 20,
                              ),
                              tooltip: idx == 0
                                  ? 'Default address'
                                  : 'Use as default address',
                              onPressed: _savingPreferences ||
                                      idx == 0 ||
                                      uid == null
                                  ? null
                                  : () {
                                      final updated = [...addresses];
                                      updated.insert(0, updated.removeAt(idx));
                                      _savePreferences(uid, addresses: updated);
                                    },
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.edit_outlined,
                                color: AppColors.accent,
                                size: 20,
                              ),
                              tooltip: 'Edit saved address',
                              onPressed: _savingPreferences
                                  ? null
                                  : () => _editPreference(
                                      addresses: addresses, index: idx),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                color: AppColors.danger,
                                size: 20,
                              ),
                              tooltip: 'Remove saved address',
                              onPressed: _savingPreferences
                                  ? null
                                  : () => _deleteAddress(addresses, idx),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                const SizedBox(height: 24),

                // 3. Notification Preferences
                Text(
                  'Notification Settings',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 10),
                GlassCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  borderRadius: 16,
                  child: Column(
                    children: [
                      SwitchListTile(
                        value: _pushNotifications,
                        title: Text(
                          'Push Notifications',
                          style: TextStyle(color: textColor, fontSize: 14),
                        ),
                        activeThumbColor: AppColors.accent,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (val) =>
                            setState(() => _pushNotifications = val),
                      ),
                      const Divider(color: AppColors.borderColor, height: 1),
                      SwitchListTile(
                        value: _smsAlerts,
                        title: Text(
                          'SMS Status Alerts',
                          style: TextStyle(color: textColor, fontSize: 14),
                        ),
                        activeThumbColor: AppColors.accent,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (val) => setState(() => _smsAlerts = val),
                      ),
                      const Divider(color: AppColors.borderColor, height: 1),
                      SwitchListTile(
                        value: _emailAlerts,
                        title: Text(
                          'Email Receipts & Reports',
                          style: TextStyle(color: textColor, fontSize: 14),
                        ),
                        activeThumbColor: AppColors.accent,
                        contentPadding: EdgeInsets.zero,
                        onChanged: (val) => setState(() => _emailAlerts = val),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // 4. App settings
                Text(
                  'App Preferences',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 10),
                GlassCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  borderRadius: 16,
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'App Theme',
                          style: TextStyle(color: textColor, fontSize: 14),
                        ),
                        trailing: Consumer(
                          builder: (context, ref, child) {
                            final mode = ref.watch(appThemeModeProvider);
                            return DropdownButton<ThemeMode>(
                              value: mode,
                              dropdownColor: isDark
                                  ? AppColors.bgSecondary
                                  : AppColors.bgSecondaryLight,
                              underline: const SizedBox(),
                              style: const TextStyle(
                                color: AppColors.accent,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                fontFamily: 'Inter',
                              ),
                              items: const [
                                DropdownMenuItem<ThemeMode>(
                                  value: ThemeMode.system,
                                  child: Text('System'),
                                ),
                                DropdownMenuItem<ThemeMode>(
                                  value: ThemeMode.light,
                                  child: Text('Light'),
                                ),
                                DropdownMenuItem<ThemeMode>(
                                  value: ThemeMode.dark,
                                  child: Text('Dark'),
                                ),
                              ],
                              onChanged: (newMode) {
                                if (newMode != null) {
                                  ref
                                      .read(appThemeModeProvider.notifier)
                                      .updateThemeMode(newMode);
                                  ToastService.show(
                                    context,
                                    'Theme updated successfully.',
                                    type: ToastType.success,
                                  );
                                }
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // 5. About Details
                const Center(
                  child: Column(
                    children: [
                      Text(
                        'IZYHEAT Customer Portal v1.0.0',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Terms of Service • Privacy Policy',
                        style: TextStyle(
                          color: AppColors.accent,
                          fontSize: 11,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // 6. Logout
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.3),
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    icon: const Icon(Icons.logout),
                    label: const Text(
                      'Log Out Account',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: _showLogoutDialog,
                  ),
                ),
                const SizedBox(height: 48),
              ],
            ),
          );
        },
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }
}
