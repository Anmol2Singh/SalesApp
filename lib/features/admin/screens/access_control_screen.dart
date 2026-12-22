// lib/features/admin/screens/access_control_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/auth/permission_registry.dart';
import '../../../core/auth/user_permissions_provider.dart';
import '../../../core/models/profile.dart';
import '../../../core/models/user_role.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import 'user_management_screen.dart' show usersListProvider;

enum _PermFilter { all, custom, allowed, blocked }

class AccessControlScreen extends ConsumerStatefulWidget {
  final bool isEmbedded;
  final String? initialUserId;

  const AccessControlScreen({
    super.key,
    this.isEmbedded = false,
    this.initialUserId,
  });

  @override
  ConsumerState<AccessControlScreen> createState() =>
      _AccessControlScreenState();
}

class _AccessControlScreenState extends ConsumerState<AccessControlScreen> {
  final TextEditingController _userSearchCtrl = TextEditingController();
  final TextEditingController _permSearchCtrl = TextEditingController();

  String _userSearch = '';
  String _permSearch = '';
  UserRole? _roleFilter;
  _PermFilter _permFilter = _PermFilter.all;

  Profile? _selectedUser;
  bool _hasAppliedInitialUser = false;

  // Draft override map for the currently selected user.
  // Contains key -> bool for every explicit override (unsaved + saved).
  // Keys NOT present in this map inherit the user's role default.
  Map<String, bool> _savedOverrides = {};
  Map<String, bool> _draftOverrides = {};
  bool _isSaving = false;
  bool _loadingOverrides = false;
  bool _loadFailed = false;

  // Accordion expansion state keyed by module.id (all collapsed by default)
  final Set<String> _expandedModules = {};

  @override
  void dispose() {
    _userSearchCtrl.dispose();
    _permSearchCtrl.dispose();
    super.dispose();
  }

  // ── Dirty state computation ────────────────────────────────────
  bool get _hasUnsavedChanges {
    if (_savedOverrides.length != _draftOverrides.length) return true;
    for (final entry in _draftOverrides.entries) {
      if (_savedOverrides[entry.key] != entry.value) return true;
    }
    return false;
  }

  int get _unsavedChangeCount {
    final keys = {..._savedOverrides.keys, ..._draftOverrides.keys};
    int count = 0;
    for (final k in keys) {
      if (_savedOverrides[k] != _draftOverrides[k]) count++;
    }
    return count;
  }

  void _syncOverridesFromDb(Map<String, bool> dbOverrides) {
    _savedOverrides = Map<String, bool>.from(dbOverrides);
    _draftOverrides = Map<String, bool>.from(dbOverrides);
  }

  bool _effectiveValue(PermissionItem item, Profile user) {
    if (item.superAdminOnly) {
      return user.isSuperAdmin;
    }
    if (_draftOverrides.containsKey(item.key)) {
      return _draftOverrides[item.key]!;
    }
    return item.defaultForProfile(user);
  }

  bool _isOverridden(String key) => _draftOverrides.containsKey(key);

  bool _canEditTarget(Profile? caller, Profile target) {
    if (caller == null) return false;
    if (!caller.isAdminOrSuperAdmin) return false;
    if (target.isSuperAdmin && !caller.isSuperAdmin) return false;
    return true;
  }

  bool _canEditItem(Profile? caller, Profile target, PermissionItem item) {
    if (!_canEditTarget(caller, target)) return false;
    if (item.superAdminOnly && caller?.isSuperAdmin != true) return false;
    // Prevent locking out oneself from the access control panel
    if (target.id == caller?.id &&
        (item.key == PermissionKeys.adminAccessControl ||
            item.key == PermissionKeys.adminPanelAccess)) {
      return false;
    }
    return true;
  }

  void _setPermission(Profile user, PermissionItem item, bool newValue) {
    final defaultVal = item.defaultForProfile(user);
    setState(() {
      if (newValue == defaultVal) {
        // Matches role default — remove explicit override to stay clean!
        _draftOverrides.remove(item.key);
      } else {
        _draftOverrides[item.key] = newValue;
      }
    });
  }

  void _revertPermission(String key) {
    setState(() {
      _draftOverrides.remove(key);
    });
  }

  void _setModuleAll(
    Profile? caller,
    Profile user,
    PermissionModule module,
    bool allow,
  ) {
    setState(() {
      for (final item in module.permissions) {
        if (!_canEditItem(caller, user, item)) continue;
        final defaultVal = item.defaultForProfile(user);
        if (allow == defaultVal) {
          _draftOverrides.remove(item.key);
        } else {
          _draftOverrides[item.key] = allow;
        }
      }
    });
  }

  void _resetModule(Profile? caller, Profile user, PermissionModule module) {
    setState(() {
      for (final item in module.permissions) {
        if (!_canEditItem(caller, user, item)) continue;
        _draftOverrides.remove(item.key);
      }
    });
  }

  Future<void> _selectUser(Profile user, {bool isWide = true}) async {
    if (_isSaving || _selectedUser?.id == user.id) return;
    if (_hasUnsavedChanges) {
      final action = await _confirmUnsavedDialog();
      if (action == null) return; // cancelled
      if (action == true) {
        final ok = await _saveChanges();
        if (!ok) return;
      }
    }

    if (!mounted) return;
    setState(() {
      _selectedUser = user;
      _savedOverrides = {};
      _draftOverrides = {};
      _expandedModules.clear();
    });
    await _loadPermissions(user);
  }

  Future<void> _loadPermissions(Profile user) async {
    setState(() {
      _loadingOverrides = true;
      _loadFailed = false;
    });
    try {
      final dbOverrides =
          await ref.refresh(userOverridesProvider(user.id).future);
      if (mounted && _selectedUser?.id == user.id) {
        setState(() {
          _syncOverridesFromDb(dbOverrides);
          _loadingOverrides = false;
        });
      }
    } catch (_) {
      if (mounted && _selectedUser?.id == user.id) {
        setState(() {
          _loadingOverrides = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<bool?> _confirmUnsavedDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Unsaved Changes',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        content: Text(
          'You have $_unsavedChangeCount unsaved permission change(s) for ${_selectedUser?.fullName ?? "this user"}. Would you like to save them before switching?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Discard',
                style: TextStyle(color: AppColors.error)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save & Switch'),
          ),
        ],
      ),
    );
  }

  Future<bool> _saveChanges() async {
    final user = _selectedUser;
    if (user == null || _isSaving || _loadingOverrides || _loadFailed) {
      return false;
    }

    final upserts = <String, bool>{};
    final deletes = <String>[];

    final allKeys = {..._savedOverrides.keys, ..._draftOverrides.keys};
    for (final key in allKeys) {
      final oldVal = _savedOverrides[key];
      final newVal = _draftOverrides[key];
      if (oldVal == newVal) continue;
      if (newVal == null) {
        deletes.add(key);
      } else {
        upserts[key] = newVal;
      }
    }

    if (upserts.isEmpty && deletes.isEmpty) return true;

    setState(() => _isSaving = true);
    try {
      await ref.read(userPermissionsServiceProvider).saveBatch(
            userId: user.id,
            upserts: upserts,
            deletes: deletes,
          );
      if (mounted) {
        setState(() {
          _savedOverrides = Map<String, bool>.from(_draftOverrides);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_outline,
                    color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Saved ${upserts.length + deletes.length} permission update(s) for ${user.fullName}.',
                  ),
                ),
              ],
            ),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save permissions: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _discardChanges() {
    setState(() {
      _draftOverrides = Map<String, bool>.from(_savedOverrides);
    });
  }

  Future<void> _confirmResetAll(Profile? caller, Profile user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Reset All to Role Defaults?',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        content: Text(
          'This will clear all custom overrides for ${user.fullName} so every permission follows their assigned role (${user.roles.map((r) => r.displayName).join(", ")}). Remember to click Save Changes afterward.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Reset All'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() {
        _draftOverrides.clear();
      });
    }
  }

  Future<void> _showCopyFromUserDialog(
    Profile? caller,
    Profile targetUser,
    List<Profile> allUsers,
  ) async {
    final candidates = allUsers.where((u) => u.id != targetUser.id).toList()
      ..sort((a, b) => a.fullName.compareTo(b.fullName));

    final picked = await showDialog<Profile>(
      context: context,
      builder: (ctx) {
        String search = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final filtered = candidates.where((u) {
              if (search.isEmpty) return true;
              final q = search.toLowerCase();
              return u.fullName.toLowerCase().contains(q) ||
                  u.email.toLowerCase().contains(q) ||
                  u.primaryRole.displayName.toLowerCase().contains(q);
            }).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: const Text('Copy Permissions From User',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
              content: SizedBox(
                width: 400,
                height: 360,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Search staff user...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        filled: true,
                        fillColor: AppColors.surfaceVariant,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onChanged: (v) => setDialogState(() => search = v),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, color: AppColors.divider),
                        itemBuilder: (_, i) {
                          final u = filtered[i];
                          return ListTile(
                            dense: true,
                            leading: _UserAvatar(user: u, radius: 16),
                            title: Text(u.fullName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 13)),
                            subtitle: Text(u.primaryRole.displayName,
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary)),
                            trailing: const Icon(Icons.content_copy,
                                size: 16, color: AppColors.primary),
                            onTap: () => Navigator.pop(ctx, u),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );

    if (picked == null) return;

    try {
      final sourceOverrides =
          await ref.read(userOverridesProvider(picked.id).future);
      if (!mounted) return;
      final newDraft = <String, bool>{};
      for (final module in PermissionRegistry.modules) {
        for (final item in module.permissions) {
          if (!_canEditItem(caller, targetUser, item)) continue;
          final sourceEffective = sourceOverrides.containsKey(item.key)
              ? sourceOverrides[item.key]!
              : item.defaultForProfile(picked);
          final targetDefault = item.defaultForProfile(targetUser);
          if (sourceEffective != targetDefault) {
            newDraft[item.key] = sourceEffective;
          }
        }
      }
      setState(() => _draftOverrides = newDraft);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Copied effective access from ${picked.fullName}. Click Save Changes to apply.',
          ),
          backgroundColor: AppColors.info,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to copy permissions: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  void _showAuditDialog(Profile user) {
    showDialog(
      context: context,
      builder: (ctx) => _PermissionAuditDialog(user: user),
    );
  }

  // ── Build ──────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final caller = ref.watch(currentProfileProvider);
    final isAllowed = caller?.isAdminOrSuperAdmin == true;

    if (!isAllowed) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: widget.isEmbedded
            ? null
            : AppBar(title: const Text('Access Control')),
        body: const Center(
          child: Text(
            'Only Administrators and Super Administrators can manage user access controls.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
        ),
      );
    }

    final usersAsync = ref.watch(usersListProvider);
    final overrideCounts =
        ref.watch(allUserOverrideCountsProvider).valueOrNull ?? const {};

    final body = usersAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  color: AppColors.error, size: 40),
              const SizedBox(height: 12),
              Text('Failed to load users: $err',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => ref.invalidate(usersListProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (users) {
        // Only auto-select a user if an explicit initialUserId was provided,
        // or on wide split-pane screens where the user list stays visible.
        if (!_hasAppliedInitialUser && users.isNotEmpty) {
          _hasAppliedInitialUser = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final isWideScreen = MediaQuery.of(context).size.width >= 900;
            if (widget.initialUserId != null) {
              final initial = users
                  .where((u) => u.id == widget.initialUserId)
                  .firstOrNull;
              if (initial != null) {
                _selectUser(initial, isWide: isWideScreen);
              }
            } else if (isWideScreen) {
              final initial = users.firstWhere(
                (u) => !u.isSuperAdmin,
                orElse: () => users.first,
              );
              _selectUser(initial, isWide: true);
            }
          });
        }

        final filteredUsers = _filterUsers(users);

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 900;

            if (isWide) {
              return Row(
                children: [
                  SizedBox(
                    width: 310,
                    child: _buildUserDirectory(
                      users: filteredUsers,
                      totalCount: users.length,
                      overrideCounts: overrideCounts,
                      isWide: true,
                    ),
                  ),
                  const VerticalDivider(width: 1, color: AppColors.border),
                  Expanded(
                    child: _selectedUser == null
                        ? _buildEmptySelectionState()
                        : _buildPermissionStudio(
                            caller: caller,
                            user: _selectedUser!,
                            allUsers: users,
                            isWide: true,
                          ),
                  ),
                ],
              );
            }

            // Mobile / narrow layout: drill-down
            if (_selectedUser != null && widget.initialUserId != null) {
              return _buildPermissionStudio(
                caller: caller,
                user: _selectedUser!,
                allUsers: users,
                isWide: false,
              );
            }

            return _selectedUser == null
                ? _buildUserDirectory(
                    users: filteredUsers,
                    totalCount: users.length,
                    overrideCounts: overrideCounts,
                    isWide: false,
                  )
                : _buildPermissionStudio(
                    caller: caller,
                    user: _selectedUser!,
                    allUsers: users,
                    isWide: false,
                  );
          },
        );
      },
    );

    if (widget.isEmbedded) {
      return Container(color: AppColors.background, child: body);
    }

    final hideAppBar =
        _selectedUser != null && MediaQuery.of(context).size.width < 900;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: hideAppBar
          ? null
          : AppBar(
              title: const Text('Access Control Panel'),
              actions: [
                if (_selectedUser != null)
                  IconButton(
                    icon: const Icon(Icons.history),
                    tooltip: 'Permission Audit Log',
                    onPressed: () => _showAuditDialog(_selectedUser!),
                  ),
              ],
            ),
      body: hideAppBar
          ? Container(
              color: AppColors.surface,
              child: SafeArea(
                top: true,
                bottom: false,
                child: body,
              ),
            )
          : body,
    );
  }

  List<Profile> _filterUsers(List<Profile> users) {
    final sorted = List<Profile>.from(users)
      ..sort((a, b) =>
          a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
    return sorted.where((u) {
      if (_roleFilter != null && !u.roles.contains(_roleFilter)) {
        return false;
      }
      if (_userSearch.trim().isNotEmpty) {
        final q = _userSearch.trim().toLowerCase();
        final matchesName = u.fullName.toLowerCase().contains(q);
        final matchesEmail = u.email.toLowerCase().contains(q);
        final matchesRole =
            u.roles.any((r) => r.displayName.toLowerCase().contains(q));
        if (!matchesName && !matchesEmail && !matchesRole) return false;
      }
      return true;
    }).toList();
  }

  void _showRoleSearchDialog() {
    final availableRoles = UserRole.values
        .where((r) => r != UserRole.customer && r != UserRole.technician)
        .toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));

    showDialog(
      context: context,
      builder: (dialogCtx) {
        String query = '';
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filtered = availableRoles.where((r) {
              if (query.trim().isEmpty) return true;
              return r.displayName
                  .toLowerCase()
                  .contains(query.trim().toLowerCase());
            }).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
              contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Filter by Role',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_roleFilter != null)
                        TextButton(
                          onPressed: () {
                            setState(() => _roleFilter = null);
                            Navigator.pop(dialogCtx);
                          },
                          child: const Text(
                            'Clear',
                            style: TextStyle(
                              color: AppColors.error,
                              fontSize: 13,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setDialogState(() => query = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Search role name...',
                      hintStyle: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: () =>
                                  setDialogState(() => query = ''),
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.surfaceVariant,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 340,
                height: 320,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (query.trim().isEmpty)
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        leading: Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: AppColors.textSecondary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        title: const Text(
                          'All Roles',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: _roleFilter == null
                            ? const Icon(Icons.check,
                                size: 18, color: AppColors.primary)
                            : null,
                        onTap: () {
                          setState(() => _roleFilter = null);
                          Navigator.pop(dialogCtx);
                        },
                      ),
                    ...filtered.map((role) {
                      final isSelected = _roleFilter == role;
                      return ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        leading: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: role.roleColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        title: Text(
                          role.displayName,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(Icons.check,
                                size: 18, color: AppColors.primary)
                            : null,
                        onTap: () {
                          setState(() => _roleFilter = role);
                          Navigator.pop(dialogCtx);
                        },
                      );
                    }),
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No matching roles found.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ── Left Pane: User Directory ──────────────────────────────────
  Widget _buildUserDirectory({
    required List<Profile> users,
    required int totalCount,
    required Map<String, int> overrideCounts,
    required bool isWide,
  }) {
    final customUsersCount =
        overrideCounts.values.where((count) => count > 0).length;

    return Container(
      color: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.divider)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.admin_panel_settings_outlined,
                          size: 18, color: AppColors.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Staff Users',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            '$totalCount users · $customUsersCount customized',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _userSearchCtrl,
                  onChanged: (v) => setState(() => _userSearch = v),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search name, email or role...',
                    hintStyle: const TextStyle(
                        fontSize: 12.5, color: AppColors.textSecondary),
                    prefixIcon: const Icon(Icons.search,
                        size: 18, color: AppColors.textSecondary),
                    suffixIcon: _userSearch.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _userSearchCtrl.clear();
                              setState(() => _userSearch = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                    filled: true,
                    fillColor: AppColors.surfaceVariant,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: _showRoleSearchDialog,
                  borderRadius: BorderRadius.circular(10),
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Filter by Role',
                      labelStyle: const TextStyle(fontSize: 12),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      suffixIcon: _roleFilter != null
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 17),
                              tooltip: 'Clear role filter',
                              onPressed: () =>
                                  setState(() => _roleFilter = null),
                            )
                          : const Icon(Icons.arrow_drop_down,
                              color: AppColors.textSecondary),
                    ),
                    child: Row(
                      children: [
                        if (_roleFilter != null) ...[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _roleFilter!.roleColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            _roleFilter?.displayName ?? 'All Roles',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: _roleFilter != null
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: AppColors.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: users.isEmpty
                ? const Center(
                    child: Text(
                      'No matching users found.',
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textSecondary),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: users.length,
                    separatorBuilder: (_, __) => const Divider(
                        height: 1, indent: 60, color: AppColors.divider),
                    itemBuilder: (_, index) {
                      final user = users[index];
                      final isSelected = _selectedUser?.id == user.id;
                      final customCount = isSelected
                          ? _draftOverrides.length
                          : (overrideCounts[user.id] ?? 0);

                      return InkWell(
                        onTap: () => _selectUser(user, isWide: isWide),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.primarySurface.withValues(alpha: 0.75)
                                : Colors.transparent,
                            border: Border(
                              left: BorderSide(
                                color: isSelected
                                    ? AppColors.primary
                                    : Colors.transparent,
                                width: 3.5,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              _UserAvatar(user: user, radius: 19),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.fullName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: isSelected
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      user.email,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        _RoleBadge(role: user.primaryRole),
                                        if (customCount > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFEEF2FF),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                  color: const Color(
                                                      0xFFC7D2FE)),
                                            ),
                                            child: Text(
                                              '$customCount custom',
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF4338CA),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (!isWide)
                                const Icon(Icons.chevron_right,
                                    color: AppColors.textSecondary, size: 20),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptySelectionState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.shield_outlined,
                size: 42, color: AppColors.primary),
          ),
          const SizedBox(height: 16),
          const Text(
            'Select a user to configure access',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Control every module, step, edit, delete, and export permission per user.',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  // ── Visible modules for a given user ───────────────────────────
  // Admin controls ('admin' module) are ONLY shown for users who
  // actually hold an Admin or Super Admin role.
  List<PermissionModule> _visibleModulesForUser(Profile user) {
    return PermissionRegistry.modules.where((m) {
      if (m.id == 'admin' && !user.isAdminOrSuperAdmin) {
        return false;
      }
      return true;
    }).toList();
  }

  List<PermissionItem> _visibleItemsForUser(
      PermissionModule module, Profile user) {
    return module.permissions.where((item) {
      if (item.superAdminOnly && !user.isSuperAdmin) return false;
      return true;
    }).toList();
  }

  // ── Right Pane: Permission Studio ──────────────────────────────
  Widget _buildPermissionStudio({
    required Profile? caller,
    required Profile user,
    required List<Profile> allUsers,
    required bool isWide,
  }) {
    if (_loadingOverrides) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Could not load permissions for ${user.fullName}.',
                textAlign: TextAlign.center),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () => _loadPermissions(user),
              child: const Text('Retry'),
            ),
            if (!isWide)
              TextButton(
                onPressed: () => setState(() => _selectedUser = null),
                child: const Text('Change User'),
              ),
          ]),
        ),
      );
    }
    final canEdit = _canEditTarget(caller, user);
    final visibleModules = _visibleModulesForUser(user);

    int totalPerms = 0;
    int allowedCount = 0;
    int customCount = 0;
    for (final m in visibleModules) {
      for (final item in _visibleItemsForUser(m, user)) {
        totalPerms++;
        if (_effectiveValue(item, user)) allowedCount++;
        if (_isOverridden(item.key)) customCount++;
      }
    }
    final blockedCount = totalPerms - allowedCount;
    final filteredModules = _getFilteredModules(user);
    final allVisibleExpanded = visibleModules.isNotEmpty &&
        visibleModules.every((m) => _expandedModules.contains(m.id));
    final bottomSafePad = MediaQuery.of(context).padding.bottom;

    final editor = Stack(
      children: [
        Column(
          children: [
            // Clean, Compact Sticky Header
            Container(
              padding: EdgeInsets.fromLTRB(
                isWide ? 20 : 12,
                isWide ? 14 : 10,
                isWide ? 20 : 12,
                10,
              ),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: const Border(
                    bottom: BorderSide(color: AppColors.border, width: 0.8)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Row 1: Calm user bar with single overflow menu
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (!isWide)
                        IconButton(
                          icon: const Icon(Icons.arrow_back_rounded, size: 22),
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Change User',
                          onPressed: () async {
                            if (_hasUnsavedChanges) {
                              final action = await _confirmUnsavedDialog();
                              if (action == null) return;
                              if (action == true) {
                                final ok = await _saveChanges();
                                if (!ok) return;
                              }
                            }
                            setState(() => _selectedUser = null);
                          },
                        ),
                      _UserAvatar(user: user, radius: isWide ? 20 : 18),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isWide ? 16.5 : 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${user.primaryRole.displayName} · $allowedCount/$totalPerms'
                              '${customCount > 0 ? ' · $customCount custom' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'More options',
                        icon: const Icon(Icons.more_vert_rounded,
                            color: AppColors.textSecondary),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        onSelected: (action) {
                          if (action == 'copy') {
                            _showCopyFromUserDialog(caller, user, allUsers);
                          } else if (action == 'audit') {
                            _showAuditDialog(user);
                          } else if (action == 'expand') {
                            setState(() {
                              if (allVisibleExpanded) {
                                _expandedModules.clear();
                              } else {
                                _expandedModules
                                    .addAll(visibleModules.map((m) => m.id));
                              }
                            });
                          } else if (action == 'reset') {
                            _confirmResetAll(caller, user);
                          }
                        },
                        itemBuilder: (_) => [
                          if (canEdit)
                            const PopupMenuItem(
                              value: 'copy',
                              child: Row(
                                children: [
                                  Icon(Icons.content_copy,
                                      size: 17, color: AppColors.primary),
                                  SizedBox(width: 10),
                                  Text('Copy from another user'),
                                ],
                              ),
                            ),
                          const PopupMenuItem(
                            value: 'audit',
                            child: Row(
                              children: [
                                Icon(Icons.history,
                                    size: 18, color: AppColors.textPrimary),
                                SizedBox(width: 10),
                                Text('View audit log'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'expand',
                            child: Row(
                              children: [
                                Icon(
                                  allVisibleExpanded
                                      ? Icons.unfold_less_rounded
                                      : Icons.unfold_more_rounded,
                                  size: 18,
                                  color: AppColors.textPrimary,
                                ),
                                const SizedBox(width: 10),
                                Text(allVisibleExpanded
                                    ? 'Collapse all modules'
                                    : 'Expand all modules'),
                              ],
                            ),
                          ),
                          if (canEdit && customCount > 0)
                            const PopupMenuItem(
                              value: 'reset',
                              child: Row(
                                children: [
                                  Icon(Icons.restart_alt,
                                      size: 18, color: AppColors.error),
                                  SizedBox(width: 10),
                                  Text('Reset all to defaults',
                                      style:
                                          TextStyle(color: AppColors.error)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (!canEdit) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lock_outline,
                              size: 14, color: Color(0xFFB45309)),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Read-only: Only Super Admins can edit this account.',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Row 2: Clean search bar + simple filter pills
                  TextField(
                    controller: _permSearchCtrl,
                    onChanged: (v) => setState(() => _permSearch = v),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'Search permissions...',
                      hintStyle: const TextStyle(
                          fontSize: 13, color: AppColors.textSecondary),
                      prefixIcon: const Icon(Icons.search,
                          size: 19, color: AppColors.textSecondary),
                      suffixIcon: _permSearch.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: () {
                                _permSearchCtrl.clear();
                                setState(() => _permSearch = '');
                              },
                            )
                          : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      filled: true,
                      fillColor: AppColors.surfaceVariant,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterPill(
                          label: 'All',
                          selected: _permFilter == _PermFilter.all,
                          onTap: () =>
                              setState(() => _permFilter = _PermFilter.all),
                        ),
                        const SizedBox(width: 6),
                        _FilterPill(
                          label: customCount > 0
                              ? 'Custom ($customCount)'
                              : 'Custom',
                          selected: _permFilter == _PermFilter.custom,
                          onTap: () =>
                              setState(() => _permFilter = _PermFilter.custom),
                        ),
                        const SizedBox(width: 6),
                        _FilterPill(
                          label: 'Allowed ($allowedCount)',
                          selected: _permFilter == _PermFilter.allowed,
                          onTap: () =>
                              setState(() => _permFilter = _PermFilter.allowed),
                        ),
                        const SizedBox(width: 6),
                        _FilterPill(
                          label: 'Blocked ($blockedCount)',
                          selected: _permFilter == _PermFilter.blocked,
                          onTap: () =>
                              setState(() => _permFilter = _PermFilter.blocked),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Modules List
            Expanded(
              child: filteredModules.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.filter_list_off,
                              size: 34, color: AppColors.textDisabled),
                          const SizedBox(height: 8),
                          const Text(
                            'No matching permissions.',
                            style: TextStyle(
                                color: AppColors.textSecondary, fontSize: 13.5),
                          ),
                          TextButton(
                            onPressed: () {
                              _permSearchCtrl.clear();
                              setState(() {
                                _permSearch = '';
                                _permFilter = _PermFilter.all;
                              });
                            },
                            child: const Text('Clear Filters'),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        isWide ? 20 : 12,
                        12,
                        isWide ? 20 : 12,
                        (_hasUnsavedChanges ? 88 : 24) + bottomSafePad,
                      ),
                      itemCount: filteredModules.length,
                      itemBuilder: (context, idx) {
                        final entry = filteredModules[idx];
                        return _buildModuleCard(
                          caller: caller,
                          user: user,
                          module: entry.module,
                          visibleItems: entry.items,
                          canEditUser: canEdit,
                        );
                      },
                    ),
            ),
          ],
        ),

        // Sticky Unsaved Changes Bar (compact, app-themed)
        if (_hasUnsavedChanges)
          Positioned(
            left: isWide ? 20 : 12,
            right: isWide ? 20 : 12,
            bottom: bottomSafePad + 12,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$_unsavedChangeCount unsaved change${_unsavedChangeCount == 1 ? '' : 's'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _isSaving ? null : _discardChanges,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Discard',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed: _isSaving ? null : _saveChanges,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.textOnPrimary,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: _isSaving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    return AbsorbPointer(absorbing: _isSaving, child: editor);
  }

  List<_FilteredModule> _getFilteredModules(Profile user) {
    final q = _permSearch.trim().toLowerCase();
    final result = <_FilteredModule>[];

    for (final module in _visibleModulesForUser(user)) {
      final moduleMatches = q.isEmpty ||
          module.title.toLowerCase().contains(q) ||
          module.subtitle.toLowerCase().contains(q);

      final items = _visibleItemsForUser(module, user).where((item) {
        final matchesSearch = moduleMatches ||
            item.label.toLowerCase().contains(q) ||
            item.description.toLowerCase().contains(q) ||
            item.key.toLowerCase().contains(q);
        if (!matchesSearch) return false;

        switch (_permFilter) {
          case _PermFilter.all:
            return true;
          case _PermFilter.custom:
            return _isOverridden(item.key);
          case _PermFilter.allowed:
            return _effectiveValue(item, user);
          case _PermFilter.blocked:
            return !_effectiveValue(item, user);
        }
      }).toList();

      if (items.isNotEmpty) {
        result.add(_FilteredModule(module: module, items: items));
      }
    }

    return result;
  }

  Widget _buildModuleCard({
    required Profile? caller,
    required Profile user,
    required PermissionModule module,
    required List<PermissionItem> visibleItems,
    required bool canEditUser,
  }) {
    final isExpanded = _expandedModules.contains(module.id) ||
        _permSearch.trim().isNotEmpty ||
        _permFilter != _PermFilter.all;

    final moduleAllItems = _visibleItemsForUser(module, user);
    int moduleAllowed = 0;
    int moduleCustom = 0;
    for (final item in moduleAllItems) {
      if (_effectiveValue(item, user)) moduleAllowed++;
      if (_isOverridden(item.key)) moduleCustom++;
    }
    final total = moduleAllItems.length;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: moduleCustom > 0
              ? const Color(0xFFC7D2FE)
              : AppColors.border.withValues(alpha: 0.75),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean, minimal module header
          InkWell(
            onTap: () {
              setState(() {
                if (_expandedModules.contains(module.id)) {
                  _expandedModules.remove(module.id);
                } else {
                  _expandedModules.add(module.id);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: module.accentColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(module.icon,
                        size: 19, color: module.accentColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          module.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '$moduleAllowed of $total allowed',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: moduleAllowed == total
                                    ? const Color(0xFF15803D)
                                    : AppColors.textSecondary,
                              ),
                            ),
                            if (moduleCustom > 0) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$moduleCustom custom',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4338CA),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (canEditUser)
                    PopupMenuButton<String>(
                      tooltip: 'Quick actions',
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.more_vert,
                          size: 19, color: AppColors.textSecondary),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      onSelected: (action) {
                        if (action == 'allow_all') {
                          _setModuleAll(caller, user, module, true);
                        } else if (action == 'block_all') {
                          _setModuleAll(caller, user, module, false);
                        } else if (action == 'reset') {
                          _resetModule(caller, user, module);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'allow_all',
                          child: Row(
                            children: [
                              Icon(Icons.check_circle_outline,
                                  size: 17, color: AppColors.success),
                              SizedBox(width: 8),
                              Text('Allow all'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'block_all',
                          child: Row(
                            children: [
                              Icon(Icons.block_outlined,
                                  size: 17, color: AppColors.error),
                              SizedBox(width: 8),
                              Text('Block all'),
                            ],
                          ),
                        ),
                        if (moduleCustom > 0)
                          const PopupMenuItem(
                            value: 'reset',
                            child: Row(
                              children: [
                                Icon(Icons.restart_alt,
                                    size: 17, color: AppColors.primary),
                                SizedBox(width: 8),
                                Text('Reset to default'),
                              ],
                            ),
                          ),
                      ],
                    ),
                  Icon(
                    isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
          ),

          // Module Permissions Rows (smooth expand/collapse animation)
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: isExpanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 1, color: AppColors.divider),
                      for (int i = 0; i < visibleItems.length; i++) ...[
                        _buildPermissionRow(
                          caller: caller,
                          user: user,
                          item: visibleItems[i],
                        ),
                        if (i < visibleItems.length - 1)
                          const Divider(
                              height: 1, indent: 14, color: AppColors.divider),
                      ],
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionRow({
    required Profile? caller,
    required Profile user,
    required PermissionItem item,
  }) {
    final defaultVal = item.defaultForProfile(user);
    final isAllowed = _effectiveValue(item, user);
    final isCustom = _isOverridden(item.key);
    final canToggle = _canEditItem(caller, user, item);

    return Container(
      color: isCustom
          ? const Color(0xFFEEF2FF).withValues(alpha: 0.4)
          : Colors.transparent,
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.label,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (isCustom) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: isAllowed
                              ? const Color(0xFFEEF2FF)
                              : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'Custom',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: isAllowed
                                ? const Color(0xFF4338CA)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  item.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (isCustom && canToggle)
            IconButton(
              icon: const Icon(Icons.undo_rounded, size: 17),
              tooltip: 'Revert to default (${defaultVal ? "On" : "Off"})',
              color: const Color(0xFF4338CA),
              visualDensity: VisualDensity.compact,
              onPressed: () => _revertPermission(item.key),
            ),
          Switch.adaptive(
            value: isAllowed,
            activeTrackColor: AppColors.success,
            onChanged: canToggle
                ? (val) => _setPermission(user, item, val)
                : null,
          ),
        ],
      ),
    );
  }
}

class _FilteredModule {
  final PermissionModule module;
  final List<PermissionItem> items;
  const _FilteredModule({required this.module, required this.items});
}

// ── Small Reusable UI Helpers ──────────────────────────────────────

class _UserAvatar extends StatelessWidget {
  final Profile user;
  final double radius;
  const _UserAvatar({required this.user, required this.radius});

  @override
  Widget build(BuildContext context) {
    final initials = user.fullName.trim().isNotEmpty
        ? user.fullName
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((p) => p[0].toUpperCase())
            .join()
        : '?';
    final colors = user.primaryRole.gradientColors;

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontSize: radius * 0.72,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  final UserRole role;
  const _RoleBadge({required this.role});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: role.roleColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        role.displayName,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: role.roleColor,
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ── Audit History Dialog ───────────────────────────────────────────
class _PermissionAuditDialog extends ConsumerWidget {
  final Profile user;
  const _PermissionAuditDialog({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auditAsync = ref.watch(userPermissionAuditProvider(user.id));

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Icon(Icons.history, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Access Audit Log · ${user.fullName}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        height: 380,
        child: auditAsync.when(
          loading: () => const Center(
              child: CircularProgressIndicator(color: AppColors.primary)),
          error: (e, _) => Center(
            child: Text('Could not load audit log: $e',
                style: const TextStyle(color: AppColors.textSecondary)),
          ),
          data: (entries) {
            if (entries.isEmpty) {
              return const Center(
                child: Text(
                  'No permission changes recorded for this user yet.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
              );
            }
            return ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: AppColors.divider),
              itemBuilder: (_, i) {
                final e = entries[i];
                final item = PermissionRegistry.findByKey(e.permissionKey);
                final color = e.action == 'granted'
                    ? AppColors.success
                    : e.action == 'revoked'
                        ? AppColors.error
                        : AppColors.primary;
                final icon = e.action == 'granted'
                    ? Icons.check_circle_outline
                    : e.action == 'revoked'
                        ? Icons.block
                        : Icons.restart_alt;
                return ListTile(
                  dense: true,
                  leading: Icon(icon, color: color, size: 20),
                  title: Text(
                    item?.label ?? e.permissionKey,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  subtitle: Text(
                    '${e.action.toUpperCase()} · ${DateFormat('dd MMM yyyy, hh:mm a').format(e.changedAt.toLocal())}',
                    style: const TextStyle(
                        fontSize: 11, color: AppColors.textSecondary),
                  ),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
