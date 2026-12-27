// lib/features/warehouse/screens/warehouses_list_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/warehouse_models.dart';
import '../providers/warehouse_providers.dart';

class WarehousesListScreen extends ConsumerStatefulWidget {
  const WarehousesListScreen({super.key});

  @override
  ConsumerState<WarehousesListScreen> createState() =>
      _WarehousesListScreenState();
}

class _WarehousesListScreenState extends ConsumerState<WarehousesListScreen> {
  String _search = '';

  Future<void> _openStoreForm([Warehouse? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final locCtrl = TextEditingController(text: existing?.location ?? '');
    final formKey = GlobalKey<FormState>();
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.warehouse,
                    color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                existing == null ? 'New Store / Warehouse' : 'Edit Store',
                style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 17,
                    fontWeight: FontWeight.w700),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Store Name *',
                      hintText: 'e.g. Pune Main Warehouse',
                      prefixIcon: Icon(LucideIcons.store, size: 18),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter store name' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: locCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Location *',
                      hintText: 'e.g. Bhosari MIDC, Pune',
                      prefixIcon: Icon(LucideIcons.mapPin, size: 18),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Enter location' : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setLocal(() => saving = true);
                      try {
                        final repo = ref.read(warehouseRepositoryProvider);
                        if (existing == null) {
                          await repo.createWarehouse(
                            name: nameCtrl.text,
                            location: locCtrl.text,
                          );
                        } else {
                          await repo.updateWarehouse(
                            id: existing.id,
                            name: nameCtrl.text,
                            location: locCtrl.text,
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setLocal(() => saving = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text('Error saving store: $e'),
                              backgroundColor: AppColors.error,
                            ),
                          );
                        }
                      }
                    },
              icon: saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(LucideIcons.check, size: 16),
              label: Text(existing == null ? 'Create Store' : 'Save Changes'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    locCtrl.dispose();

    if (saved == true && mounted) {
      ref.invalidate(warehousesProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.success,
          content: Text(existing == null
              ? 'Store created successfully.'
              : 'Store updated successfully.'),
        ),
      );
    }
  }

  Future<void> _toggleActive(Warehouse w) async {
    final next = !w.isActive;
    try {
      await ref.read(warehouseRepositoryProvider).setWarehouseActive(w.id, next);
      ref.invalidate(warehousesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              next
                  ? '"${w.name}" activated.'
                  : '"${w.name}" deactivated.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _deleteStore(Warehouse w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Store?'),
        content: Text(
          'Delete "${w.name}" and all ${w.itemCount} item(s) inside it? This action cannot be undone.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(warehouseRepositoryProvider).deleteWarehouse(w.id);
      ref.invalidate(warehousesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('"${w.name}" deleted.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error deleting store: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  String _fmtTotal(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final warehousesAsync = ref.watch(warehousesProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              final profile = ref.read(currentProfileProvider);
              context.go(profile == null
                  ? AppRoutes.login
                  : getRoleHome(profile.primaryRole));
            }
          },
        ),
        title: const Text('Store / Warehouse'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(warehousesProvider),
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openStoreForm(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.plus),
        label: const Text('New Store'),
      ),
      body: warehousesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(LucideIcons.triangleAlert,
                    size: 40, color: AppColors.error),
                const SizedBox(height: 12),
                Text(
                  'Could not load stores.\n$e',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => ref.invalidate(warehousesProvider),
                  icon: const Icon(LucideIcons.refreshCw, size: 16),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (stores) {
          final q = _search.trim().toLowerCase();
          final filtered = q.isEmpty
              ? stores
              : stores
                  .where((w) =>
                      w.name.toLowerCase().contains(q) ||
                      w.location.toLowerCase().contains(q))
                  .toList();

          final activeCount = stores.where((w) => w.isActive).length;
          final totalSkus = stores.fold<int>(0, (s, w) => s + w.itemCount);
          final totalUnits = stores.fold<double>(0, (s, w) => s + w.totalQty);

          return RefreshIndicator(
            onRefresh: () async => ref.refresh(warehousesProvider.future),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // KPI Strip
                        Row(
                          children: [
                            Expanded(
                              child: _KpiTile(
                                icon: LucideIcons.warehouse,
                                label: 'Stores',
                                value: '${stores.length}',
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _KpiTile(
                                icon: LucideIcons.circleCheck,
                                label: 'Active',
                                value: '$activeCount',
                                color: AppColors.success,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _KpiTile(
                                icon: LucideIcons.boxes,
                                label: 'SKUs',
                                value: '$totalSkus',
                                color: const Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _KpiTile(
                                icon: LucideIcons.layers,
                                label: 'Units',
                                value: _fmtTotal(totalUnits),
                                color: const Color(0xFFD97706),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Search bar
                        if (stores.isNotEmpty) ...[
                          TextField(
                            decoration: InputDecoration(
                              hintText: 'Search store by name or location...',
                              prefixIcon: const Icon(LucideIcons.search,
                                  size: 18, color: AppColors.textSecondary),
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide:
                                    const BorderSide(color: AppColors.border),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide:
                                    const BorderSide(color: AppColors.border),
                              ),
                            ),
                            onChanged: (v) => setState(() => _search = v),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Empty state
                        if (stores.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(36),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary
                                        .withValues(alpha: 0.08),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    LucideIcons.warehouse,
                                    size: 40,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  'No Stores / Warehouses Yet',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Create your first store or warehouse to track inventory quantities, import via Excel, and auto-deduct stock on deals.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 13.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                FilledButton.icon(
                                  onPressed: () => _openStoreForm(),
                                  icon: const Icon(LucideIcons.plus, size: 18),
                                  label: const Text('Create First Store'),
                                ),
                              ],
                            ),
                          )
                        else if (filtered.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                'No stores matching "$_search"',
                                style: const TextStyle(
                                    color: AppColors.textSecondary),
                              ),
                            ),
                          )
                        else
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final w = constraints.maxWidth;
                              final cols = w >= 920
                                  ? 4
                                  : w >= 620
                                      ? 3
                                      : 2;
                              final ratio = cols == 2 ? 0.88 : 0.94;
                              return GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  mainAxisSpacing: 14,
                                  crossAxisSpacing: 14,
                                  childAspectRatio: ratio,
                                ),
                                itemCount: filtered.length,
                                itemBuilder: (context, idx) {
                                  final store = filtered[idx];
                                  return _StoreSquareCard(
                                    store: store,
                                    totalLabel: _fmtTotal(store.totalQty),
                                    onTap: () => context.push(
                                      '/inventory/warehouses/${store.id}',
                                      extra: store,
                                    ),
                                    onEdit: () => _openStoreForm(store),
                                    onToggleActive: () => _toggleActive(store),
                                    onDelete: () => _deleteStore(store),
                                  );
                                },
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _KpiTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreSquareCard extends StatelessWidget {
  final Warehouse store;
  final String totalLabel;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;
  final VoidCallback onDelete;

  const _StoreSquareCard({
    required this.store,
    required this.totalLabel,
    required this.onTap,
    required this.onEdit,
    required this.onToggleActive,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final active = store.isActive;
    final accent = active ? AppColors.primary : Colors.grey.shade500;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: active ? AppColors.border : Colors.grey.shade300,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top illustrated warehouse banner with status pill & 3-dots menu
              Expanded(
                flex: 11,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _WarehouseIllustrationPainter(active: active),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFFDCFCE7)
                              : Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          active ? 'Active' : 'Inactive',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? const Color(0xFF15803D)
                                : Colors.grey.shade700,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          tooltip: 'Store options',
                          icon: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.9),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.more_vert,
                                size: 16, color: AppColors.textPrimary),
                          ),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          onSelected: (v) {
                            if (v == 'edit') onEdit();
                            if (v == 'toggle') onToggleActive();
                            if (v == 'delete') onDelete();
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Row(
                                children: [
                                  Icon(LucideIcons.pencil,
                                      size: 16, color: AppColors.textPrimary),
                                  SizedBox(width: 10),
                                  Text('Edit'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'toggle',
                              child: Row(
                                children: [
                                  Icon(
                                    active
                                        ? LucideIcons.circlePause
                                        : LucideIcons.circleCheck,
                                    size: 16,
                                    color: active
                                        ? const Color(0xFFD97706)
                                        : AppColors.success,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(active ? 'Deactivate' : 'Activate'),
                                ],
                              ),
                            ),
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(LucideIcons.trash2,
                                      size: 16, color: AppColors.error),
                                  SizedBox(width: 10),
                                  Text('Delete',
                                      style: TextStyle(color: AppColors.error)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom store details & footer stats (compact, overflow-proof)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      store.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color:
                            active ? AppColors.textPrimary : Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const Icon(LucideIcons.mapPin,
                            size: 11, color: AppColors.textSecondary),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            store.location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              '${store.itemCount} item${store.itemCount == 1 ? '' : 's'}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Text(
                            '$totalLabel qty',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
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
      ),
    );
  }
}

class _WarehouseIllustrationPainter extends CustomPainter {
  final bool active;
  const _WarehouseIllustrationPainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Soft sky gradient background
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: active
            ? const [Color(0xFFEEF2FF), Color(0xFFDBEAFE)]
            : [Colors.grey.shade200, Colors.grey.shade300],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), bgPaint);

    // Subtle ground stripe
    final groundPaint = Paint()
      ..color = active
          ? const Color(0xFFCBD5E1).withValues(alpha: 0.55)
          : Colors.grey.shade400.withValues(alpha: 0.35);
    canvas.drawRect(Rect.fromLTWH(0, h * 0.84, w, h * 0.16), groundPaint);

    final primary = active ? const Color(0xFF1E3A8A) : Colors.grey.shade600;
    final roof = active ? const Color(0xFF312E81) : Colors.grey.shade700;
    final wall = active ? Colors.white : Colors.grey.shade100;
    final shutter = active ? const Color(0xFFE2E8F0) : Colors.grey.shade300;
    final boxColor = active ? const Color(0xFFF59E0B) : Colors.grey.shade500;
    final boxDark = active ? const Color(0xFFD97706) : Colors.grey.shade600;

    // Warehouse main building body
    final bw = w * 0.58;
    final bh = h * 0.44;
    final bx = (w - bw) * 0.5;
    final by = h * 0.40;

    final wallRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(bx, by, bw, bh),
      bottomLeft: const Radius.circular(3),
      bottomRight: const Radius.circular(3),
    );
    canvas.drawRRect(wallRect, Paint()..color = wall);
    canvas.drawRRect(
      wallRect,
      Paint()
        ..color = primary.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Pitched roof
    final roofPath = Path()
      ..moveTo(bx - bw * 0.08, by + 2)
      ..lineTo(w * 0.5, by - h * 0.18)
      ..lineTo(bx + bw * 1.08, by + 2)
      ..close();
    canvas.drawPath(roofPath, Paint()..color = roof);

    // Roller shutter door
    final dw = bw * 0.46;
    final dh = bh * 0.68;
    final dx = bx + (bw - dw) * 0.5;
    final dy = by + bh - dh;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(dx, dy, dw, dh),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      ),
      Paint()..color = shutter,
    );
    final slatPaint = Paint()
      ..color = primary.withValues(alpha: 0.22)
      ..strokeWidth = 1.0;
    for (int i = 1; i <= 4; i++) {
      final ly = dy + (dh / 5) * i;
      canvas.drawLine(Offset(dx + 2, ly), Offset(dx + dw - 2, ly), slatPaint);
    }

    // Small crates stacked next to the bay
    final crateSize = (w * 0.10).clamp(9.0, 18.0);
    final cy = h * 0.84 - crateSize;
    final cx = bx + bw - crateSize * 0.3;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(cx, cy, crateSize, crateSize),
          const Radius.circular(2)),
      Paint()..color = boxColor,
    );
    canvas.drawLine(
      Offset(cx + crateSize * 0.5, cy),
      Offset(cx + crateSize * 0.5, cy + crateSize),
      Paint()
        ..color = boxDark
        ..strokeWidth = 1,
    );
    final topCrate = crateSize * 0.78;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(cx + (crateSize - topCrate) * 0.5, cy - topCrate - 1,
              topCrate, topCrate),
          const Radius.circular(2)),
      Paint()..color = boxDark,
    );
  }

  @override
  bool shouldRepaint(covariant _WarehouseIllustrationPainter oldDelegate) =>
      oldDelegate.active != active;
}
