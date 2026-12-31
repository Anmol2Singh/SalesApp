import '../providers/app_config_provider.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/models/product.dart';
import '../../../core/models/app_company.dart';
import '../../../core/models/inventory_item.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/providers/company_provider.dart';
import '../providers/inventory_provider.dart';
import '../providers/manage_boq_items_provider.dart';
import 'product_catalog_screen.dart';
import '../../../core/services/excel_service.dart';

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _itemSearchController = TextEditingController();
  final TextEditingController _productSearchController =
      TextEditingController();
  final TextEditingController _suppSearchController = TextEditingController();

  String _itemSearchQuery = '';
  String _productSearchQuery = '';
  String _suppSearchQuery = '';
  bool _itemsSortAscending = true;
  final Set<String> _selectedItemIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _itemSearchController.dispose();
    _productSearchController.dispose();
    _suppSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inventoryAsync = ref.watch(inventoryProvider);
    final isProductAddUnlocked = ref.watch(productAddUnlockedProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        title: const Text(
          'Inventory & Products',
          style: TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => context.pop(),
        ),
        actions: [
          AnimatedBuilder(
            animation: _tabController.animation ?? _tabController,
            builder: (context, _) {
              final animVal = _tabController.animation?.value ??
                  _tabController.index.toDouble();
              final isProducts = animVal.round() == 2;
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder:
                    (Widget? currentChild, List<Widget> previousChildren) {
                  return Stack(
                    alignment: Alignment.centerRight,
                    children: <Widget>[
                      ...previousChildren,
                      if (currentChild != null) currentChild,
                    ],
                  );
                },
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.08, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: isProducts
                    ? Row(
                        key: const ValueKey('actions_products'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon:
                                const Icon(Icons.download, color: Colors.white),
                            tooltip: 'Export Products',
                            onPressed: () {
                              final products =
                                  ref.read(productsProvider).valueOrNull ?? [];
                              if (products.isNotEmpty) {
                                ExcelService.exportProducts(context, products);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('No products to export.')),
                                );
                              }
                            },
                          ),
                        ],
                      )
                    : Row(
                        key: const ValueKey('actions_items_supp'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.file_download_outlined,
                                color: Colors.white),
                            tooltip: 'Download Template',
                            onPressed: () {
                              final products =
                                  ref.read(productsProvider).valueOrNull ?? [];
                              ExcelService.downloadInventoryTemplate(context,
                                  products: products);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.upload_file,
                                color: Colors.white),
                            tooltip: 'Import Excel',
                            onPressed: () => _importExcel(context, ref),
                          ),
                          IconButton(
                            icon:
                                const Icon(Icons.download, color: Colors.white),
                            tooltip: 'Export Excel',
                            onPressed: () {
                              final items = inventoryAsync.valueOrNull ?? [];
                              if (items.isNotEmpty) {
                                final products =
                                    ref.read(productsProvider).valueOrNull ??
                                        [];
                                ExcelService.exportInventoryItems(
                                    context, items,
                                    products: products);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('No items to export.')),
                                );
                              }
                            },
                          ),
                        ],
                      ),
              );
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(
              fontFamily: 'Inter', fontWeight: FontWeight.bold, fontSize: 14),
          tabs: const [
            Tab(
              icon: Icon(Icons.inventory_2_outlined, size: 20),
              text: 'Items',
            ),
            Tab(
              icon: Icon(Icons.list_alt_outlined, size: 20),
              text: 'Supplementary',
            ),
            Tab(
              icon: Icon(Icons.sell_outlined, size: 20),
              text: 'Sell Products',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildItemsTab(inventoryAsync),
          _buildSupplementaryTab(),
          _buildSellProductsTab(),
        ],
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _tabController.animation ?? _tabController,
        builder: (context, _) {
          final animVal = _tabController.animation?.value ??
              _tabController.index.toDouble();
          final activeTab = animVal.round().clamp(0, 2);

          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder:
                (Widget? currentChild, List<Widget> previousChildren) {
              return Stack(
                alignment: Alignment.bottomRight,
                clipBehavior: Clip.none,
                children: <Widget>[
                  ...previousChildren,
                  if (currentChild != null) currentChild,
                ],
              );
            },
            transitionBuilder: (child, animation) {
              return FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale:
                      Tween<double>(begin: 0.85, end: 1.0).animate(animation),
                  child: child,
                ),
              );
            },
            child: activeTab == 0
                ? FloatingActionButton.extended(
                    key: const ValueKey('fab_items'),
                    heroTag: null,
                    onPressed: () => _showAddItemDialog(context, ref),
                    backgroundColor: AppColors.primary,
                    icon: const Icon(Icons.add, color: Colors.white),
                    label: const Text(
                      'Add Item',
                      style: TextStyle(
                          color: Colors.white,
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.bold),
                    ),
                  )
                : (activeTab == 1
                    ? FloatingActionButton.extended(
                        key: const ValueKey('fab_supp'),
                        heroTag: null,
                        onPressed: () =>
                            _showAddSupplementaryDialog(context, ref),
                        backgroundColor: AppColors.primary,
                        icon: const Icon(Icons.add, color: Colors.white),
                        label: const Text(
                          'Add Supplementary',
                          style: TextStyle(
                              color: Colors.white,
                              fontFamily: 'Inter',
                              fontWeight: FontWeight.bold),
                        ),
                      )
                    : FloatingActionButton.extended(
                        key: const ValueKey('fab_products'),
                        heroTag: null,
                        tooltip: isProductAddUnlocked
                            ? 'Add Product'
                            : 'Product creation is locked. Enable in Admin > Configuration to add products.',
                        backgroundColor: isProductAddUnlocked
                            ? AppColors.primary
                            : Colors.blueGrey.shade600,
                        onPressed: () {
                          if (!isProductAddUnlocked) {
                            _showProductAddLockedDialog(context);
                          } else {
                            _showAddProductDialog(context);
                          }
                        },
                        icon: Icon(
                            isProductAddUnlocked
                                ? Icons.add
                                : Icons.lock_outline,
                            color: Colors.white),
                        label: Text(
                          isProductAddUnlocked
                              ? 'Add Product'
                              : 'Add Product (Locked)',
                          style: const TextStyle(
                              color: Colors.white,
                              fontFamily: 'Inter',
                              fontWeight: FontWeight.bold),
                        ),
                      )),
          );
        },
      ),
    );
  }

  // ==========================================
  // TAB 1: SELL PRODUCTS
  // ==========================================
  Widget _buildSellProductsTab() {
    final productsAsync = ref.watch(productsProvider);
    final isProductAddUnlocked = ref.watch(productAddUnlockedProvider);

    return productsAsync.when(
      data: (products) {
        final filteredProducts = products.where((p) {
          if (_productSearchQuery.isEmpty) return true;
          final q = _productSearchQuery.toLowerCase();
          final nameMatch = p.name.toLowerCase().contains(q);
          final catMatch = (p.category ?? '').toLowerCase().contains(q);
          return nameMatch || catMatch;
        }).toList();

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              color: Colors.white,
              child: TextField(
                controller: _productSearchController,
                decoration: InputDecoration(
                  hintText: 'Search products by name or category...',
                  prefixIcon:
                      const Icon(Icons.search, color: AppColors.primary),
                  suffixIcon: _productSearchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _productSearchController.clear();
                            setState(() => _productSearchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.background,
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                ),
                onChanged: (val) =>
                    setState(() => _productSearchQuery = val.trim()),
              ),
            ),
            Expanded(
              child: filteredProducts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.inventory_outlined,
                              size: 54, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            _productSearchQuery.isEmpty
                                ? 'No sellable products found.'
                                : 'No products matching "$_productSearchQuery"',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              color: AppColors.textSecondary,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isProductAddUnlocked
                                  ? AppColors.primary
                                  : Colors.blueGrey.shade600,
                            ),
                            onPressed: () {
                              if (!isProductAddUnlocked) {
                                _showProductAddLockedDialog(context);
                              } else {
                                _showAddProductDialog(context);
                              }
                            },
                            icon: Icon(
                                isProductAddUnlocked
                                    ? Icons.add
                                    : Icons.lock_outline,
                                color: Colors.white),
                            label: Text(
                              isProductAddUnlocked
                                  ? 'Add Product'
                                  : 'Add Product (Locked)',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: filteredProducts.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        final product = filteredProducts[index];
                        return _buildProductCard(product);
                      },
                    ),
            ),
          ],
        );
      },
      loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary)),
      error: (e, _) => Center(child: Text('Error loading products: $e')),
    );
  }

  Widget _buildProductCard(Product product) {
    final capacities = product.baseSpecs.capacities;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Name, Category, Menu
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.solar_power,
                      color: AppColors.primary, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (product.category != null &&
                              product.category!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primarySurface,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                product.category!,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: product.isActive
                                  ? Colors.green.shade50
                                  : Colors.red.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              product.isActive ? 'Active' : 'Inactive',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: product.isActive
                                    ? Colors.green.shade700
                                    : Colors.red.shade700,
                              ),
                            ),
                          ),
                          Builder(builder: (context) {
                            final assignedCompany = ref
                                .watch(companyForProductProvider(product.id));
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.indigo.shade50,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.apartment,
                                      size: 12, color: Colors.indigo.shade700),
                                  const SizedBox(width: 4),
                                  Text(
                                    assignedCompany.name,
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.indigo.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Colors.blueGrey),
                  onSelected: (val) {
                    if (val == 'edit') {
                      _showEditProductDialog(context, product);
                    } else if (val == 'subsystems') {
                      _showSubSystemsModal(context, product);
                    } else if (val == 'delete') {
                      _confirmDeleteProduct(context, product);
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined,
                              size: 18, color: AppColors.primary),
                          SizedBox(width: 8),
                          Text('Edit Name / Category'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'subsystems',
                      child: Row(
                        children: [
                          Icon(Icons.account_tree_outlined,
                              size: 18, color: AppColors.primary),
                          SizedBox(width: 8),
                          Text('Manage Sub-Systems'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline,
                              size: 18, color: AppColors.error),
                          SizedBox(width: 8),
                          Text('Delete Product',
                              style: TextStyle(color: AppColors.error)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Capacities Section
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.straighten,
                            size: 16, color: AppColors.textSecondary),
                        const SizedBox(width: 6),
                        Text(
                          'Capacities & Sizes (${capacities.length})',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    InkWell(
                      onTap: () => _showManageCapacityDialog(context, product),
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.tune,
                                size: 14, color: AppColors.primary),
                            SizedBox(width: 4),
                            Text(
                              'Manage Capacity',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (capacities.isEmpty)
                  Text(
                    'No capacities configured yet. Tap "Manage Capacity" to add size/capacity options.',
                    style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: Colors.grey.shade500),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: capacities.map((cap) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          cap,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Items Treated as Products Section
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.link,
                          size: 16, color: AppColors.textSecondary),
                      const SizedBox(width: 6),
                      const Flexible(
                        child: Text(
                          'Items Treated as Products',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: product.baseSpecs.linkedItems.isNotEmpty
                              ? const Color(0xFFEFF6FF)
                              : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: product.baseSpecs.linkedItems.isNotEmpty
                                ? const Color(0xFFBFDBFE)
                                : Colors.grey.shade300,
                          ),
                        ),
                        child: Text(
                          '${product.baseSpecs.linkedItems.length} selected',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: product.baseSpecs.linkedItems.isNotEmpty
                                ? const Color(0xFF1E40AF)
                                : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () => _showLinkItemsDialog(context, product),
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tune, size: 14, color: AppColors.primary),
                        SizedBox(width: 3),
                        Text(
                          'Manage items',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 2: ITEMS (EXISTING INVENTORY)
  // ==========================================
  Widget _buildItemsTab(AsyncValue<List<dynamic>> inventoryAsync) {
    return inventoryAsync.when(
      data: (items) {
        final typedItems = List<InventoryItem>.from(items);
        final filteredItems = typedItems.where((item) {
          if (_itemSearchQuery.isEmpty) return true;
          final q = _itemSearchQuery.toLowerCase();
          final nameMatch = item.itemName.toLowerCase().contains(q);
          final hsnMatch = (item.hsnSac ?? '').toLowerCase().contains(q);
          return nameMatch || hsnMatch;
        }).toList();

        filteredItems.sort((a, b) => _itemsSortAscending
            ? a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase())
            : b.itemName.toLowerCase().compareTo(a.itemName.toLowerCase()));

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              color: Colors.white,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _itemSearchController,
                      decoration: InputDecoration(
                        hintText: 'Search items by name or HSN code...',
                        prefixIcon:
                            const Icon(Icons.search, color: AppColors.primary),
                        suffixIcon: _itemSearchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _itemSearchController.clear();
                                  setState(() => _itemSearchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: AppColors.background,
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: 0, horizontal: 16),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                      ),
                      onChanged: (val) =>
                          setState(() => _itemSearchQuery = val.trim()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Tooltip(
                      message: _itemsSortAscending
                          ? 'Sort: A-Z (Click for Z-A)'
                          : 'Sort: Z-A (Click for A-Z)',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(
                            () => _itemsSortAscending = !_itemsSortAscending),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _itemsSortAscending
                                    ? Icons.arrow_downward
                                    : Icons.arrow_upward,
                                size: 14,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _itemsSortAscending ? 'A-Z' : 'Z-A',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_selectedItemIds.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: const Color(0xFFEFF6FF),
                child: Row(
                  children: [
                    Text(
                      '${_selectedItemIds.length} selected',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1E40AF),
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      onPressed: () {
                        setState(() {
                          if (_selectedItemIds.length == filteredItems.length) {
                            _selectedItemIds.clear();
                          } else {
                            _selectedItemIds
                                .addAll(filteredItems.map((e) => e.id));
                          }
                        });
                      },
                      child: Text(
                        _selectedItemIds.length == filteredItems.length
                            ? 'Deselect All'
                            : 'Select All',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.error,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.delete,
                          size: 14, color: Colors.white),
                      label: Text('Delete (${_selectedItemIds.length})',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () =>
                          _confirmBulkDelete(context, ref, typedItems),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: filteredItems.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.inventory_2_outlined,
                              size: 54, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            _itemSearchQuery.isEmpty
                                ? 'No inventory items found.'
                                : 'No items matching "$_itemSearchQuery"',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              color: AppColors.textSecondary,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary),
                            onPressed: () => _showAddItemDialog(context, ref),
                            icon: const Icon(Icons.add, color: Colors.white),
                            label: const Text('Add Item',
                                style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: filteredItems.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final item = filteredItems[index];
                        final isSelected = _selectedItemIds.contains(item.id);
                        final hasAnySelection = _selectedItemIds.isNotEmpty;

                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFF1F5F9)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF0F172A)
                                  : Colors.grey.shade200,
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Checkbox(
                                value: isSelected,
                                activeColor: const Color(0xFF0F172A),
                                checkColor: Colors.white,
                                side: BorderSide(
                                  color: isSelected
                                      ? const Color(0xFF0F172A)
                                      : (hasAnySelection
                                          ? const Color(0xFF475569)
                                          : const Color(0xFFCBD5E1)),
                                  width: 1.5,
                                ),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4)),
                                visualDensity: VisualDensity.compact,
                                onChanged: (val) {
                                  setState(() {
                                    if (val == true) {
                                      _selectedItemIds.add(item.id);
                                    } else {
                                      _selectedItemIds.remove(item.id);
                                    }
                                  });
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      item.itemName,
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        if (item.uom != null &&
                                            item.uom!.trim().isNotEmpty) ...[
                                          _buildBadge(
                                              'Unit: ${item.uom!.trim()}'),
                                          const SizedBox(width: 6),
                                        ],
                                        _buildBadge(
                                            'GST: ${item.gstRate.truncateToDouble() == item.gstRate ? item.gstRate.toInt() : item.gstRate}%'),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (item.price > 0)
                                    Text(
                                      '₹${item.price.truncateToDouble() == item.price ? item.price.toInt().toString() : item.price.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined,
                                            size: 18, color: Colors.blueGrey),
                                        onPressed: () => _showEditItemDialog(
                                            context, ref, item),
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            size: 18, color: Colors.redAccent),
                                        onPressed: () =>
                                            _confirmDelete(context, ref, item),
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
      loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary)),
      error: (err, _) => Center(child: Text('Error: $err')),
    );
  }

  void _confirmBulkDelete(
      BuildContext context, WidgetRef ref, List<InventoryItem> allItems) {
    if (_selectedItemIds.isEmpty) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Delete ${_selectedItemIds.length} Items'),
        content: Text(
            'Are you sure you want to delete ${_selectedItemIds.length} selected items? This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                final supabase = ref.read(supabaseClientProvider);
                final idsToDelete = _selectedItemIds.toList();
                final deletedNames = allItems
                    .where((it) => _selectedItemIds.contains(it.id))
                    .map((it) => it.itemName.toLowerCase())
                    .toSet();

                // 1. Delete from inventory_items
                await supabase
                    .from('inventory_items')
                    .delete()
                    .inFilter('id', idsToDelete);

                // 2. Clean up from linked_items in products
                final allProducts =
                    ref.read(productsProvider).valueOrNull ?? [];
                for (final p in allProducts) {
                  final updated = List<String>.from(p.baseSpecs.linkedItems)
                    ..removeWhere(
                        (name) => deletedNames.contains(name.toLowerCase()));
                  if (updated.length != p.baseSpecs.linkedItems.length) {
                    final rawSpecs = Map<String, dynamic>.from(p.baseSpecs.raw);
                    rawSpecs['linked_items'] = updated;
                    await supabase.from('products').update({
                      'base_specs': rawSpecs,
                      'updated_at': DateTime.now().toUtc().toIso8601String(),
                    }).eq('id', p.id);
                  }
                }

                setState(() {
                  _selectedItemIds.clear();
                });

                ref.invalidate(inventoryProvider);
                ref.invalidate(productsProvider);

                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Deleted ${idsToDelete.length} items successfully.'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text('Error deleting items: $e'),
                        backgroundColor: AppColors.error),
                  );
                }
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildBadge(String text, {Color? color, Color? textColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color ?? AppColors.primarySurface,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textColor ?? AppColors.primary,
        ),
      ),
    );
  }

  // ==========================================
  // PRODUCT ACTIONS & DIALOGS
  // ==========================================
  void _showProductAddLockedDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: const [
            Icon(Icons.lock, color: AppColors.error),
            SizedBox(width: 8),
            Text('Product Creation Locked',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: const Text(
          'Product additions are globally locked in System Configuration to maintain catalog integrity. To add a new product, please unlock product additions.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.go('/admin/configuration');
            },
            child: const Text('Go to Configuration'),
          ),
        ],
      ),
    );
  }

  void _showAddProductDialog(BuildContext context) {
    final nameController = TextEditingController();
    final categoryController = TextEditingController();
    final companies = ref.read(appCompaniesProvider).valueOrNull ??
        AppCompany.defaultCompanies;
    final defaultCompany = ref.read(defaultCompanyProvider);
    String selectedCompanyId = defaultCompany.id;
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.add_shopping_cart, color: AppColors.primary),
              SizedBox(width: 8),
              Text('Add New Product',
                  style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.bold,
                      fontSize: 18)),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Product Name *',
                      hintText: 'e.g. Commercial Heat Pump',
                      prefixIcon: Icon(Icons.label_outline),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: categoryController,
                    decoration: const InputDecoration(
                      labelText: 'Category *',
                      hintText: 'e.g. HVAC, Access Control, SWH',
                      prefixIcon: Icon(Icons.category_outlined),
                    ),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCompanyId,
                    decoration: const InputDecoration(
                      labelText: 'Default Company (Quotations & Deals)',
                      prefixIcon: Icon(Icons.apartment),
                    ),
                    items: companies.map((c) {
                      return DropdownMenuItem<String>(
                        value: c.id,
                        child: Text(
                          c.isDefault ? '${c.name} (Default)' : c.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedCompanyId = val);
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
              style:
                  ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setModalState(() => isSaving = true);
                      try {
                        final supabase = ref.read(supabaseClientProvider);
                        await supabase.from('products').insert({
                          'name': nameController.text.trim(),
                          'category': categoryController.text.trim(),
                          'company_id': selectedCompanyId,
                          'base_specs': {
                            'quotation_fields': [],
                            'boq_required_fields': [],
                            'capacities': [],
                            'company_id': selectedCompanyId,
                          },
                          'is_active': true,
                        });
                        ref.invalidate(productsProvider);
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Product added successfully!'),
                                backgroundColor: AppColors.success),
                          );
                        }
                      } catch (e) {
                        if (e.toString().contains('PRODUCT_ADD_LOCKED')) {
                          if (ctx.mounted && Navigator.canPop(ctx))
                            Navigator.pop(ctx);
                          _showProductAddLockedDialog(context);
                        } else if (ctx.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text('Error adding product: $e'),
                                backgroundColor: AppColors.error),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setModalState(() => isSaving = false);
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Text('Add Product',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditProductDialog(BuildContext context, Product product) {
    final nameController = TextEditingController(text: product.name);
    final categoryController =
        TextEditingController(text: product.category ?? '');
    final companies = ref.read(appCompaniesProvider).valueOrNull ??
        AppCompany.defaultCompanies;
    final defaultCompany = ref.read(defaultCompanyProvider);
    String selectedCompanyId = product.companyId ?? defaultCompany.id;
    if (!companies.any((c) => c.id == selectedCompanyId)) {
      selectedCompanyId = defaultCompany.id;
    }
    bool isActive = product.isActive;
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Edit Product',
              style:
                  TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.bold)),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                        labelText: 'Product Name *',
                        prefixIcon: Icon(Icons.label_outline)),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: categoryController,
                    decoration: const InputDecoration(
                        labelText: 'Category *',
                        prefixIcon: Icon(Icons.category_outlined)),
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCompanyId,
                    decoration: const InputDecoration(
                      labelText: 'Default Company (Quotations & Deals)',
                      prefixIcon: Icon(Icons.apartment),
                    ),
                    items: companies.map((c) {
                      return DropdownMenuItem<String>(
                        value: c.id,
                        child: Text(
                          c.isDefault ? '${c.name} (Default)' : c.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedCompanyId = val);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Product is Active',
                        style: TextStyle(fontFamily: 'Inter', fontSize: 14)),
                    value: isActive,
                    onChanged: (val) => setModalState(() => isActive = val),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              style:
                  ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setModalState(() => isSaving = true);
                      try {
                        final supabase = ref.read(supabaseClientProvider);
                        final updatedSpecs = Map<String, dynamic>.from(
                            product.baseSpecs.toJson());
                        updatedSpecs['company_id'] = selectedCompanyId;

                        await supabase.from('products').update({
                          'name': nameController.text.trim(),
                          'category': categoryController.text.trim(),
                          'is_active': isActive,
                          'company_id': selectedCompanyId,
                          'base_specs': updatedSpecs,
                          'updated_at': DateTime.now().toUtc().toIso8601String(),
                        }).eq('id', product.id);

                        ref.invalidate(productsProvider);
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Product updated successfully'),
                                backgroundColor: AppColors.success),
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text('Error: $e'),
                                backgroundColor: AppColors.error),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setModalState(() => isSaving = false);
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Text('Save Changes',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteProduct(BuildContext context, Product product) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Product'),
        content: Text('Are you sure you want to delete "${product.name}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                final supabase = ref.read(supabaseClientProvider);
                await supabase.from('products').update({
                  'deleted_at': DateTime.now().toUtc().toIso8601String(),
                }).eq('id', product.id);
                ref.invalidate(productsProvider);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Product removed successfully'),
                        backgroundColor: AppColors.success),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text('Error deleting product: $e'),
                        backgroundColor: AppColors.error),
                  );
                }
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // MANAGE CAPACITY DIALOG
  // ==========================================
  void _showManageCapacityDialog(BuildContext context, Product product) {
    final initialCapacities = List<String>.from(product.baseSpecs.capacities);
    final currentCapacities = List<String>.from(product.baseSpecs.capacities);
    final Map<String, String> renamedCapacities = {};
    final Set<String> deletedCapacities = {};
    final capacityInputController = TextEditingController();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.tune, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Capacities for ${product.name}',
                  style: const TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.bold,
                      fontSize: 17),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 450,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Define capacities or ratings (e.g. 500 LPD, 1000 LPD, 5 kW, 10 kW).\nEach capacity is automatically linked as an item in the Items tab for price management.',
                    style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: capacityInputController,
                          decoration: InputDecoration(
                            hintText: 'e.g. 500 LPD or 10 kW',
                            filled: true,
                            fillColor: AppColors.background,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  BorderSide(color: Colors.grey.shade300),
                            ),
                          ),
                          onSubmitted: (val) {
                            final trimmed = val.trim();
                            if (trimmed.isNotEmpty &&
                                !currentCapacities.contains(trimmed)) {
                              setModalState(() {
                                currentCapacities.add(trimmed);
                                capacityInputController.clear();
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () {
                          final trimmed = capacityInputController.text.trim();
                          if (trimmed.isNotEmpty &&
                              !currentCapacities.contains(trimmed)) {
                            setModalState(() {
                              currentCapacities.add(trimmed);
                              capacityInputController.clear();
                            });
                          }
                        },
                        child: const Text('Add',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Active Capacities:',
                    style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w600,
                        fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  if (currentCapacities.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: const Center(
                        child: Text(
                          'No capacities added yet.',
                          style: TextStyle(
                              fontFamily: 'Inter',
                              color: AppColors.textSecondary,
                              fontSize: 13),
                        ),
                      ),
                    )
                  else
                    Container(
                      constraints: const BoxConstraints(maxHeight: 250),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade200),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: currentCapacities.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, idx) {
                          final cap = currentCapacities[idx];
                          return ListTile(
                            dense: true,
                            title: Text(cap,
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              'Item Name: ${product.name} - $cap',
                              style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  color: AppColors.textSecondary),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined,
                                      size: 18, color: AppColors.primary),
                                  tooltip: 'Edit Capacity',
                                  onPressed: () async {
                                    final editController =
                                        TextEditingController(text: cap);
                                    final updated = await showDialog<String>(
                                      context: ctx,
                                      builder: (editCtx) => AlertDialog(
                                        title: const Text('Edit Capacity'),
                                        content: TextField(
                                          controller: editController,
                                          autofocus: true,
                                          decoration: const InputDecoration(
                                            labelText: 'Capacity / Rating',
                                            hintText: 'e.g. 500 LPD',
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(editCtx),
                                            child: const Text('Cancel'),
                                          ),
                                          ElevatedButton(
                                            onPressed: () {
                                              final text =
                                                  editController.text.trim();
                                              if (text.isNotEmpty)
                                                Navigator.pop(editCtx, text);
                                            },
                                            child: const Text('Update'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (updated != null &&
                                        updated.isNotEmpty &&
                                        updated != cap) {
                                      setModalState(() {
                                        if (initialCapacities.contains(cap)) {
                                          renamedCapacities[cap] = updated;
                                        }
                                        currentCapacities[idx] = updated;
                                      });
                                    }
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: AppColors.error),
                                  tooltip:
                                      'Delete Capacity & remove from Items',
                                  onPressed: () {
                                    setModalState(() {
                                      final removed =
                                          currentCapacities.removeAt(idx);
                                      if (initialCapacities.contains(removed)) {
                                        deletedCapacities.add(removed);
                                      }
                                    });
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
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
              style:
                  ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: isSaving
                  ? null
                  : () async {
                      setModalState(() => isSaving = true);
                      try {
                        final supabase = ref.read(supabaseClientProvider);

                        // 1. Process deletions in inventory_items
                        for (final delCap in deletedCapacities) {
                          final itemName = '${product.name} - $delCap';
                          await supabase
                              .from('inventory_items')
                              .delete()
                              .eq('item_name', itemName);
                        }

                        // 2. Process renames in inventory_items
                        for (final entry in renamedCapacities.entries) {
                          final oldName = '${product.name} - ${entry.key}';
                          final newName = '${product.name} - ${entry.value}';
                          await supabase.from('inventory_items').update(
                              {'item_name': newName}).eq('item_name', oldName);
                        }

                        // 3. Process new additions / ensures in inventory_items
                        for (final cap in currentCapacities) {
                          final itemName = '${product.name} - $cap';
                          final existing = await supabase
                              .from('inventory_items')
                              .select('id')
                              .eq('item_name', itemName)
                              .maybeSingle();
                          if (existing == null) {
                            await supabase.from('inventory_items').insert({
                              'item_name': itemName,
                              'price': 0.0,
                              'uom': 'NOS',
                              'created_at': DateTime.now().toUtc().toIso8601String(),
                            });
                          }
                        }

                        // 4. Update product base_specs
                        final rawSpecs =
                            Map<String, dynamic>.from(product.baseSpecs.raw);
                        rawSpecs['capacities'] = currentCapacities;

                        await supabase.from('products').update({
                          'base_specs': rawSpecs,
                          'updated_at': DateTime.now().toUtc().toIso8601String(),
                        }).eq('id', product.id);

                        ref.invalidate(productsProvider);
                        ref.invalidate(inventoryProvider);

                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  'Capacities & matching Items synchronized successfully!'),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text('Error updating capacities: $e'),
                                backgroundColor: AppColors.error),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setModalState(() => isSaving = false);
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Text('Save Capacities',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // LINK ITEMS TO PRODUCT DIALOG (TREAT AS PRODUCT)
  // ==========================================
  void _showLinkItemsDialog(BuildContext context, Product product) async {
    // 1. Collect all capacities across ALL products to exclude capacity items
    final allProducts = ref.read(productsProvider).valueOrNull ?? [];
    final excludedNames = <String>{};
    for (final p in allProducts) {
      for (final cap in p.baseSpecs.capacities) {
        final c = cap.trim().toLowerCase();
        excludedNames.add(c);
        excludedNames.add('${p.name.trim().toLowerCase()} - $c');
        excludedNames.add('${p.name.trim().toLowerCase()} -$c');
        excludedNames.add('${p.name.trim().toLowerCase()}-$c');
      }
      // Exclude items already added to any other sell product
      if (p.id != product.id) {
        for (final li in p.baseSpecs.linkedItems) {
          excludedNames.add(li.trim().toLowerCase());
        }
      }
    }

    // 2. Fetch inventory items
    final inventoryAsync = ref.read(inventoryProvider);
    List<InventoryItem> allItems = [];
    if (inventoryAsync.hasValue) {
      allItems = inventoryAsync.value!;
    } else {
      allItems = await ref.read(inventoryProvider.future);
    }

    // 3. Filter out items created using capacity of any product
    final availableItems = allItems.where((item) {
      final nameLower = item.itemName.trim().toLowerCase();
      if (excludedNames.contains(nameLower)) return false;
      for (final p in allProducts) {
        final prefix = '${p.name.trim().toLowerCase()} - ';
        if (nameLower.startsWith(prefix)) {
          final remainder = nameLower.substring(prefix.length).trim();
          if (p.baseSpecs.capacities
              .any((c) => c.trim().toLowerCase() == remainder)) {
            return false;
          }
        }
      }
      return true;
    }).toList();

    availableItems.sort(
        (a, b) => a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase()));

    // 4. Current selected items
    final selectedItems = Set<String>.from(product.baseSpecs.linkedItems);
    String searchQuery = '';
    bool isSaving = false;

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = availableItems.where((item) {
            if (searchQuery.isEmpty) return true;
            return item.itemName
                .toLowerCase()
                .contains(searchQuery.toLowerCase());
          }).toList();

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.link, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Link Items to ${product.name}',
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.bold,
                            fontSize: 17),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Select items treated as this product (${selectedItems.length} selected)',
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              height: 500,
              child: Column(
                children: [
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Search items...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      filled: true,
                      fillColor: AppColors.background,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                    ),
                    onChanged: (val) =>
                        setModalState(() => searchQuery = val.trim()),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Available Items (${filtered.length})',
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            color: AppColors.textSecondary),
                      ),
                      if (filtered.isNotEmpty)
                        Row(
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact),
                              onPressed: () {
                                setModalState(() {
                                  for (final it in filtered) {
                                    selectedItems.add(it.itemName);
                                  }
                                });
                              },
                              child: const Text('Select All',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact),
                              onPressed: () {
                                setModalState(() {
                                  for (final it in filtered) {
                                    selectedItems.remove(it.itemName);
                                  }
                                });
                              },
                              child: const Text('Clear',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.grey)),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching items found.',
                              style: TextStyle(
                                  fontFamily: 'Inter',
                                  color: AppColors.textSecondary,
                                  fontSize: 13),
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final item = filtered[idx];
                              final isSelected =
                                  selectedItems.contains(item.itemName);
                              return CheckboxListTile(
                                dense: true,
                                value: isSelected,
                                title: Text(
                                  item.itemName,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    fontSize: 13,
                                  ),
                                ),
                                subtitle: item.price > 0
                                    ? Text(
                                        '₹${item.price.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary),
                                      )
                                    : null,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                                onChanged: (val) {
                                  setModalState(() {
                                    if (val == true) {
                                      selectedItems.add(item.itemName);
                                    } else {
                                      selectedItems.remove(item.itemName);
                                    }
                                  });
                                },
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
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary),
                onPressed: isSaving
                    ? null
                    : () async {
                        setModalState(() => isSaving = true);
                        try {
                          final supabase = ref.read(supabaseClientProvider);
                          final rawSpecs =
                              Map<String, dynamic>.from(product.baseSpecs.raw);
                          rawSpecs['linked_items'] = selectedItems.toList();

                          await supabase.from('products').update({
                            'base_specs': rawSpecs,
                            'updated_at': DateTime.now().toUtc().toIso8601String(),
                          }).eq('id', product.id);

                          ref.invalidate(productsProvider);

                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content:
                                    Text('Linked items updated successfully!'),
                                backgroundColor: AppColors.success,
                              ),
                            );
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text('Error linking items: $e'),
                                  backgroundColor: AppColors.error),
                            );
                          }
                        } finally {
                          if (ctx.mounted)
                            setModalState(() => isSaving = false);
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : const Text('Save Items',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // SUB-SYSTEMS MODAL (BOQ ITEMS LINKED TO PRODUCT)
  // ==========================================
  void _showSubSystemsModal(BuildContext context, Product product) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.85,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              // Modal Header
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: BoxDecoration(
                  border:
                      Border(bottom: BorderSide(color: Colors.grey.shade200)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.account_tree_outlined,
                          color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sub-Systems for ${product.name}',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const Text(
                            'Accessories & items customer purchases with this product',
                            style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),

              // Sub-Systems List
              Expanded(
                child: Consumer(
                  builder: (context, ref, _) {
                    final boqItemsAsync =
                        ref.watch(productBoqItemsProvider(product.id));

                    return boqItemsAsync.when(
                      data: (items) {
                        if (items.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.format_list_bulleted,
                                    size: 48, color: Colors.grey.shade400),
                                const SizedBox(height: 12),
                                Text(
                                  'No sub-systems configured for ${product.name}.',
                                  style: const TextStyle(
                                      fontFamily: 'Inter',
                                      color: AppColors.textSecondary),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Tap "+ Add Sub-System" below to add from inventory.',
                                  style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: 12,
                                      color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: items.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, idx) {
                            final item = items[idx];
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 14,
                                    backgroundColor: AppColors.primary
                                        .withValues(alpha: 0.1),
                                    child: Text(
                                      '${idx + 1}',
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.itemName,
                                          style: const TextStyle(
                                            fontFamily: 'Inter',
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            _buildBadge(
                                                'Unit: ${item.defaultUnit}'),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline,
                                        size: 20, color: AppColors.error),
                                    tooltip: 'Remove Sub-System',
                                    onPressed: () async {
                                      try {
                                        final supabase =
                                            ref.read(supabaseClientProvider);
                                        await supabase
                                            .from('product_boq_items')
                                            .delete()
                                            .eq('id', item.id);
                                        ref.invalidate(productBoqItemsProvider(
                                            product.id));
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                                content: Text('Error: $e'),
                                                backgroundColor:
                                                    AppColors.error),
                                          );
                                        }
                                      }
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                      loading: () => const Center(
                          child: CircularProgressIndicator(
                              color: AppColors.primary)),
                      error: (e, _) =>
                          Center(child: Text('Error loading sub-systems: $e')),
                    );
                  },
                ),
              ),

              // Bottom Add Button
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Colors.grey.shade200)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.add, color: Colors.white),
                    label: const Text(
                      'Add Sub-System from Inventory',
                      style: TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                    onPressed: () =>
                        _showInventorySearchPicker(context, product.id),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showInventorySearchPicker(BuildContext context, String productId) {
    final inventoryAsync = ref.read(inventoryProvider);
    final allItems = inventoryAsync.valueOrNull ?? [];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (pickerCtx) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (context, setPickerState) {
            final filtered = allItems.where((item) {
              return item.itemName
                  .toLowerCase()
                  .contains(searchQuery.toLowerCase());
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.75,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Select Item from Inventory',
                        style: TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.bold,
                            fontSize: 17),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(pickerCtx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Search inventory items...',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      fillColor: AppColors.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (val) => setPickerState(() => searchQuery = val),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              searchQuery.isEmpty
                                  ? 'No inventory items available.'
                                  : 'No items match "$searchQuery"',
                              style: const TextStyle(
                                  color: AppColors.textSecondary),
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final invItem = filtered[idx];
                              return ListTile(
                                title: Text(invItem.itemName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                    'Unit: ${invItem.uom ?? "NOS"} | Price: ₹${invItem.price}'),
                                trailing: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(pickerCtx);
                                    _promptAddBoqDetailsAndSave(
                                      context,
                                      productId,
                                      invItem.itemName,
                                      invItem.id,
                                      invItem.uom ?? 'NOS',
                                    );
                                  },
                                  child: const Text('Add',
                                      style: TextStyle(color: Colors.white)),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _promptAddBoqDetailsAndSave(
    BuildContext context,
    String productId,
    String itemName,
    String inventoryItemId,
    String defaultUom,
  ) {
    final unitController = TextEditingController(text: defaultUom);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Configure "$itemName"',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: unitController,
              decoration: const InputDecoration(
                  labelText: 'Default Unit (e.g. NOS, MTR, SET)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              try {
                final supabase = ref.read(supabaseClientProvider);
                await supabase.from('product_boq_items').insert({
                  'product_id': productId,
                  'item_name': itemName,
                  'inventory_item_id': inventoryItemId,
                  'default_unit': unitController.text.trim().isEmpty
                      ? 'NOS'
                      : unitController.text.trim(),
                });
                ref.invalidate(productBoqItemsProvider(productId));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Item added to product!'),
                        backgroundColor: AppColors.success),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text('Error adding item: $e'),
                        backgroundColor: AppColors.error),
                  );
                }
              }
            },
            child: const Text('Add to Product',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // INVENTORY ITEMS DIALOGS & ACTIONS
  // ==========================================
  void _showAddItemDialog(BuildContext context, WidgetRef ref) {
    final nameController = TextEditingController();
    final hsnController = TextEditingController();
    final unitController = TextEditingController(text: 'NOS');
    final priceController = TextEditingController(text: '0');
    final gstController = TextEditingController(text: '18');
    final warrantyController = TextEditingController(text: '12');
    final allProducts = ref.read(productsProvider).valueOrNull ?? [];
    String? selectedProductName;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(Icons.inventory_2, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text('New Inventory Item',
                      style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                          labelText: 'Item Name *',
                          prefixIcon: Icon(Icons.label_outline)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: hsnController,
                      decoration: const InputDecoration(
                          labelText: 'HSN / SAC Code',
                          prefixIcon: Icon(Icons.numbers)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: unitController,
                      decoration: const InputDecoration(
                          labelText: 'Unit (UOM) *',
                          prefixIcon: Icon(Icons.scale)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: priceController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Default Price (₹)',
                          prefixIcon: Icon(Icons.currency_rupee)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: gstController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'GST Rate (%)',
                        prefixIcon: Icon(Icons.percent),
                        helperText: 'Default GST rate (e.g. 5, 12, 18)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: warrantyController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Warranty Period (Months)',
                        prefixIcon: Icon(Icons.verified_user_outlined),
                        helperText:
                            'e.g. 12 or 24 months from customer purchase date',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: selectedProductName,
                      decoration: const InputDecoration(
                        labelText: 'Under Product (Optional)',
                        prefixIcon: Icon(Icons.sell_outlined),
                        helperText:
                            'Select sell product if treated as product name',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None (Standard Item)',
                              style: TextStyle(color: Colors.grey)),
                        ),
                        ...allProducts.map((p) => DropdownMenuItem<String?>(
                              value: p.name,
                              child: Text(p.name),
                            )),
                      ],
                      onChanged: (newVal) async {
                        if (newVal != null && newVal != selectedProductName) {
                          final confirmed = await showDialog<bool>(
                            context: ctx,
                            builder: (alertCtx) => AlertDialog(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                              title: const Row(
                                children: [
                                  Icon(Icons.info_outline,
                                      color: AppColors.primary),
                                  SizedBox(width: 8),
                                  Text('Treat as Product?'),
                                ],
                              ),
                              content: const Text(
                                "it will be treated as product name, if it's just a side/extra item don't select this",
                                style: TextStyle(
                                    fontFamily: 'Inter', fontSize: 14),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(alertCtx, false),
                                  child: const Text('Cancel'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary),
                                  onPressed: () =>
                                      Navigator.pop(alertCtx, true),
                                  child: const Text('OK',
                                      style: TextStyle(color: Colors.white)),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            setModalState(() => selectedProductName = newVal);
                          } else {
                            setModalState(() {});
                          }
                        } else if (newVal == null) {
                          setModalState(() => selectedProductName = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = nameController.text.trim();
                          if (name.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Item name is required.')));
                            return;
                          }

                          setModalState(() => isSaving = true);
                          try {
                            final items =
                                ref.read(inventoryProvider).valueOrNull ?? [];
                            final exists = items.any((i) =>
                                i.itemName.toLowerCase() == name.toLowerCase());
                            if (exists) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text(
                                          'An item with this name already exists.'),
                                      backgroundColor: AppColors.error),
                                );
                                setModalState(() => isSaving = false);
                              }
                              return;
                            }

                            final supabase = ref.read(supabaseClientProvider);
                            await supabase.from('inventory_items').insert({
                              'item_name': name,
                              'hsn_sac': hsnController.text.trim(),
                              'uom': unitController.text.trim(),
                              'price':
                                  double.tryParse(priceController.text) ?? 0.0,
                              'gst_rate':
                                  double.tryParse(gstController.text.trim()) ??
                                      18.0,
                              'warranty_months': int.tryParse(
                                      warrantyController.text.trim()) ??
                                  12,
                            });

                            // If Under Product is selected, link item to that product
                            if (selectedProductName != null) {
                              final matchedProd = allProducts.firstWhereOrNull(
                                  (p) => p.name == selectedProductName);
                              if (matchedProd != null) {
                                final updatedLinked = List<String>.from(
                                    matchedProd.baseSpecs.linkedItems);
                                if (!updatedLinked.contains(name)) {
                                  updatedLinked.add(name);
                                  final rawSpecs = Map<String, dynamic>.from(
                                      matchedProd.baseSpecs.raw);
                                  rawSpecs['linked_items'] = updatedLinked;
                                  await supabase.from('products').update({
                                    'base_specs': rawSpecs,
                                    'updated_at':
                                        DateTime.now().toUtc().toIso8601String(),
                                  }).eq('id', matchedProd.id);
                                  ref.invalidate(productsProvider);
                                }
                              }
                            }

                            ref.invalidate(inventoryProvider);
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Item added successfully!'),
                                    backgroundColor: AppColors.success),
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                    content: Text('Error: $e'),
                                    backgroundColor: AppColors.error),
                              );
                            }
                          } finally {
                            if (ctx.mounted)
                              setModalState(() => isSaving = false);
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                      : const Text('Save Item',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showEditItemDialog(BuildContext context, WidgetRef ref, dynamic item) {
    final nameController = TextEditingController(text: item.itemName);
    final hsnController = TextEditingController(text: item.hsnSac ?? '');
    final unitController = TextEditingController(text: item.uom ?? 'NOS');
    final priceController = TextEditingController(text: item.price.toString());
    final gstController = TextEditingController(
      text: item.gstRate.truncateToDouble() == item.gstRate
          ? item.gstRate.toInt().toString()
          : item.gstRate.toString(),
    );
    final warrantyController =
        TextEditingController(text: '${item.warrantyMonths}');
    final allProducts = ref.read(productsProvider).valueOrNull ?? [];
    Product? initialProduct;
    for (final p in allProducts) {
      if (p.baseSpecs.linkedItems.contains(item.itemName)) {
        initialProduct = p;
        break;
      }
    }
    String? selectedProductName = initialProduct?.name;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(Icons.edit, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text('Edit Inventory Item',
                      style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                          labelText: 'Item Name *',
                          prefixIcon: Icon(Icons.label_outline)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: hsnController,
                      decoration: const InputDecoration(
                          labelText: 'HSN / SAC Code',
                          prefixIcon: Icon(Icons.numbers)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: unitController,
                      decoration: const InputDecoration(
                          labelText: 'Unit (UOM) *',
                          prefixIcon: Icon(Icons.scale)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: priceController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Default Price (₹)',
                          prefixIcon: Icon(Icons.currency_rupee)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: gstController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'GST Rate (%)',
                        prefixIcon: Icon(Icons.percent),
                        helperText: 'Default GST rate (e.g. 5, 12, 18)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: warrantyController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Warranty Period (Months)',
                        prefixIcon: Icon(Icons.verified_user_outlined),
                        helperText:
                            'e.g. 12 or 24 months from customer purchase date',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      initialValue: selectedProductName,
                      decoration: const InputDecoration(
                        labelText: 'Under Product (Optional)',
                        prefixIcon: Icon(Icons.sell_outlined),
                        helperText:
                            'Select sell product if treated as product name',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None (Standard Item)',
                              style: TextStyle(color: Colors.grey)),
                        ),
                        ...allProducts.map((p) => DropdownMenuItem<String?>(
                              value: p.name,
                              child: Text(p.name),
                            )),
                      ],
                      onChanged: (newVal) async {
                        if (newVal != null && newVal != selectedProductName) {
                          final confirmed = await showDialog<bool>(
                            context: ctx,
                            builder: (alertCtx) => AlertDialog(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                              title: const Row(
                                children: [
                                  Icon(Icons.info_outline,
                                      color: AppColors.primary),
                                  SizedBox(width: 8),
                                  Text('Treat as Product?'),
                                ],
                              ),
                              content: const Text(
                                "it will be treated as product name, if it's just a side/extra item don't select this",
                                style: TextStyle(
                                    fontFamily: 'Inter', fontSize: 14),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(alertCtx, false),
                                  child: const Text('Cancel'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary),
                                  onPressed: () =>
                                      Navigator.pop(alertCtx, true),
                                  child: const Text('OK',
                                      style: TextStyle(color: Colors.white)),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            setModalState(() => selectedProductName = newVal);
                          } else {
                            setModalState(() {});
                          }
                        } else if (newVal == null) {
                          setModalState(() => selectedProductName = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final name = nameController.text.trim();
                          if (name.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Item name is required.')));
                            return;
                          }

                          setModalState(() => isSaving = true);
                          try {
                            final supabase = ref.read(supabaseClientProvider);
                            await supabase.from('inventory_items').update({
                              'item_name': name,
                              'hsn_sac': hsnController.text.trim(),
                              'uom': unitController.text.trim(),
                              'price':
                                  double.tryParse(priceController.text) ?? 0.0,
                              'gst_rate':
                                  double.tryParse(gstController.text.trim()) ??
                                      18.0,
                              'warranty_months': int.tryParse(
                                      warrantyController.text.trim()) ??
                                  12,
                            }).eq('id', item.id);

                            // Update linked_items in products if changed or renamed
                            final oldName = item.itemName as String;
                            if (selectedProductName != initialProduct?.name ||
                                name != oldName) {
                              // 1. If old product existed, remove old name
                              if (initialProduct != null) {
                                final updatedOld = List<String>.from(
                                    initialProduct.baseSpecs.linkedItems)
                                  ..remove(oldName)
                                  ..remove(name);
                                final rawOld = Map<String, dynamic>.from(
                                    initialProduct.baseSpecs.raw);
                                rawOld['linked_items'] = updatedOld;
                                await supabase.from('products').update({
                                  'base_specs': rawOld,
                                  'updated_at':
                                      DateTime.now().toUtc().toIso8601String(),
                                }).eq('id', initialProduct.id);
                              }
                              // 2. If new product selected, add name
                              if (selectedProductName != null) {
                                final newProd = allProducts.firstWhereOrNull(
                                    (p) => p.name == selectedProductName);
                                if (newProd != null) {
                                  final updatedNew = List<String>.from(
                                      newProd.baseSpecs.linkedItems)
                                    ..remove(oldName);
                                  if (!updatedNew.contains(name))
                                    updatedNew.add(name);
                                  final rawNew = Map<String, dynamic>.from(
                                      newProd.baseSpecs.raw);
                                  rawNew['linked_items'] = updatedNew;
                                  await supabase.from('products').update({
                                    'base_specs': rawNew,
                                    'updated_at':
                                        DateTime.now().toUtc().toIso8601String(),
                                  }).eq('id', newProd.id);
                                }
                              }
                              ref.invalidate(productsProvider);
                            }

                            ref.invalidate(inventoryProvider);
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('Item updated successfully!'),
                                    backgroundColor: AppColors.success),
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                    content: Text('Error: $e'),
                                    backgroundColor: AppColors.error),
                              );
                            }
                          } finally {
                            if (ctx.mounted)
                              setModalState(() => isSaving = false);
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                      : const Text('Save Changes',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref, dynamic item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Item'),
        content: Text('Are you sure you want to delete "${item.itemName}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                final supabase = ref.read(supabaseClientProvider);
                await supabase
                    .from('inventory_items')
                    .delete()
                    .eq('id', item.id);
                ref.invalidate(inventoryProvider);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Item deleted successfully'),
                        backgroundColor: AppColors.success),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text('Error: $e'),
                        backgroundColor: AppColors.error),
                  );
                }
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _importExcel(BuildContext context, WidgetRef ref) async {
    bool dialogShown = false;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
      );

      if (files.isEmpty) {
        return;
      }

      final pickedFile = files.first;
      final bytes = await pickedFile.readAsBytes();

      if (bytes.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Could not read the selected Excel file.'),
                backgroundColor: AppColors.error),
          );
        }
        return;
      }

      // Show non-dismissible loading dialog while importing
      if (context.mounted) {
        dialogShown = true;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => PopScope(
            canPop: false,
            child: Center(
              child: Card(
                elevation: 8,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(strokeWidth: 3),
                      SizedBox(height: 20),
                      Text(
                        'Importing Inventory Items...',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Please wait, parsing & updating items...',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      final excel = Excel.decodeBytes(bytes);

      final supabase = ref.read(supabaseClientProvider);
      final existingDbRows = await supabase
          .from('inventory_items')
          .select('id, item_name, hsn_sac, uom, price, gst_rate, warranty_months');

      final Map<String, Map<String, dynamic>> existingItemMap = {};
      for (final row in (existingDbRows as List)) {
        final m = Map<String, dynamic>.from(row as Map);
        final name = (m['item_name'] ?? '').toString().trim().toLowerCase();
        if (name.isNotEmpty) {
          existingItemMap[name] = m;
        }
      }

      final existingProducts = ref.read(productsProvider).valueOrNull ?? [];
      final Map<String, Product> productByName = {};
      final Map<String, List<String>> productLinkedItems = {};
      final Map<String, Map<String, dynamic>> productRawSpecs = {};

      for (final p in existingProducts) {
        productByName[p.name.trim().toLowerCase()] = p;
        productLinkedItems[p.id] = List<String>.from(p.baseSpecs.linkedItems);
        productRawSpecs[p.id] = Map<String, dynamic>.from(p.baseSpecs.raw);
      }

      final Set<String> modifiedProductIds = {};
      int importedCount = 0;
      int updatedCount = 0;
      int skippedCount = 0;

      for (var table in excel.tables.keys) {
        final sheet = excel.tables[table];
        if (sheet == null) continue;

        int nameCol = -1;
        int underProductCol = -1;
        int hsnCol = -1;
        int unitCol = -1;
        int priceCol = -1;
        int gstCol = -1;
        int warrantyCol = -1;

        bool isFirstRow = true;
        for (var row in sheet.rows) {
          if (isFirstRow) {
            isFirstRow = false;
            // Parse headers to locate columns dynamically if headers exist
            for (int i = 0; i < row.length; i++) {
              final header =
                  row[i]?.value?.toString().toLowerCase().trim() ?? '';
              if (header.isEmpty) continue;

              final isIdOrCode = header == 'id' ||
                  header.contains('item id') ||
                  header.contains('item code') ||
                  header.contains('sr no') ||
                  header.contains('sr.') ||
                  header == '#';

              if (header.contains('under product') ||
                  header.contains('product category') ||
                  header.contains('category')) {
                underProductCol = i;
              } else if (!isIdOrCode &&
                  (header.contains('item name') ||
                      header.contains('product name') ||
                      header.contains('material') ||
                      header == 'item' ||
                      header == 'name' ||
                      header.contains('description'))) {
                // If nameCol not yet identified, or if this header explicitly contains 'name'
                if (nameCol == -1 || header.contains('name')) {
                  nameCol = i;
                }
              } else if (header.contains('hsn') || header.contains('sac')) {
                hsnCol = i;
              } else if (header.contains('unit') || header.contains('uom')) {
                unitCol = i;
              } else if (header.contains('gst') || header.contains('tax')) {
                gstCol = i;
              } else if (header.contains('price') ||
                  header.contains('cost') ||
                  header.contains('rate') ||
                  header.contains('amount') ||
                  header.contains('₹')) {
                priceCol = i;
              } else if (header.contains('warranty')) {
                warrantyCol = i;
              }
            }

            // Fallback column positions if headers weren't found
            if (nameCol == -1) {
              final firstHeader = row.isNotEmpty
                  ? row[0]?.value?.toString().toLowerCase().trim() ?? ''
                  : '';
              if (row.length > 1 &&
                  (firstHeader == '#' ||
                      firstHeader.contains('id') ||
                      firstHeader.contains('sr'))) {
                nameCol = 1;
              } else {
                nameCol = 0;
              }
            }
            final offset = (nameCol == 0) ? 0 : 1;
            if (underProductCol == -1 && row.length > 1 + offset) {
              underProductCol = 1 + offset;
            }
            if (hsnCol == -1 && row.length > 2 + offset) {
              hsnCol = 2 + offset;
            }
            if (unitCol == -1 && row.length > 3 + offset) {
              unitCol = 3 + offset;
            }
            if (priceCol == -1 && row.length > 4 + offset) {
              priceCol = 4 + offset;
            }
            if (gstCol == -1 && row.length > 5 + offset) {
              gstCol = 5 + offset;
            }
            if (warrantyCol == -1 && row.length > 6 + offset) {
              warrantyCol = 6 + offset;
            }
            continue;
          }

          if (row.isEmpty) continue;

          final itemNameCell = (nameCol >= 0 && row.length > nameCol)
              ? row[nameCol]?.value
              : null;
          final underProductCell =
              underProductCol >= 0 && row.length > underProductCol
                  ? row[underProductCol]?.value
                  : null;
          final hsnCell =
              (hsnCol >= 0 && row.length > hsnCol) ? row[hsnCol]?.value : null;
          final unitCell = (unitCol >= 0 && row.length > unitCol)
              ? row[unitCol]?.value
              : null;
          final priceCell = (priceCol >= 0 && row.length > priceCol)
              ? row[priceCol]?.value
              : null;
          final gstCell =
              (gstCol >= 0 && row.length > gstCol) ? row[gstCol]?.value : null;
          final warrantyCell = (warrantyCol >= 0 && row.length > warrantyCol)
              ? row[warrantyCol]?.value
              : null;

          final itemName = itemNameCell?.toString().trim();
          if (itemName == null || itemName.isEmpty) continue;

          final underProductName = underProductCell?.toString().trim();
          final hasUnderProduct = underProductName != null &&
              underProductName.isNotEmpty &&
              underProductName != '-';

          // If under product category is specified, check if it matches a sell product
          if (hasUnderProduct) {
            final matchedProd = productByName[underProductName.toLowerCase()];
            if (matchedProd != null) {
              final list = productLinkedItems[matchedProd.id]!;
              if (!list.any((x) => x.toLowerCase() == itemName.toLowerCase())) {
                list.add(itemName);
                modifiedProductIds.add(matchedProd.id);
              }
            }
          }

          final hsn = hsnCell?.toString().trim() ?? '';
          final unit = unitCell?.toString().trim() ?? 'NOS';

          double price = 0.0;
          if (priceCell != null) {
            if (priceCell is DoubleCellValue) {
              price = priceCell.value;
            } else if (priceCell is IntCellValue) {
              price = priceCell.value.toDouble();
            } else {
              price = double.tryParse(priceCell
                      .toString()
                      .replaceAll('₹', '')
                      .replaceAll(',', '')
                      .trim()) ??
                  0.0;
            }
          }

          double gstRate = 18.0;
          if (gstCell != null) {
            if (gstCell is DoubleCellValue) {
              gstRate = gstCell.value;
            } else if (gstCell is IntCellValue) {
              gstRate = gstCell.value.toDouble();
            } else {
              gstRate = double.tryParse(
                      gstCell.toString().replaceAll('%', '').trim()) ??
                  18.0;
            }
          }

          int warranty = 12;
          if (warrantyCell != null) {
            if (warrantyCell is IntCellValue) {
              warranty = warrantyCell.value;
            } else if (warrantyCell is DoubleCellValue) {
              warranty = warrantyCell.value.toInt();
            } else {
              warranty = int.tryParse(warrantyCell
                      .toString()
                      .replaceAll(RegExp(r'[^0-9]'), '')) ??
                  12;
            }
          }

          final cleanItemName = itemName.trim();
          final lowerName = cleanItemName.toLowerCase();

          if (existingItemMap.containsKey(lowerName)) {
            final existing = existingItemMap[lowerName]!;
            final oldHsn = (existing['hsn_sac'] ?? '').toString().trim();
            final oldUom = (existing['uom'] ?? 'NOS').toString().trim();
            final oldPrice = (existing['price'] as num?)?.toDouble() ?? 0.0;
            final oldGst = (existing['gst_rate'] as num?)?.toDouble() ?? 18.0;
            final oldWarranty = (existing['warranty_months'] as num?)?.toInt() ?? 12;

            final bool hasChanges = (hsn.isNotEmpty && hsn != oldHsn) ||
                (unit.isNotEmpty && unit != oldUom) ||
                (price != oldPrice) ||
                (gstRate != oldGst) ||
                (warranty != oldWarranty);

            if (hasChanges) {
              await supabase.from('inventory_items').update({
                if (hsn.isNotEmpty) 'hsn_sac': hsn,
                'uom': unit,
                'price': price,
                'gst_rate': gstRate,
                'warranty_months': warranty,
              }).eq('id', existing['id']);

              existing['hsn_sac'] = hsn;
              existing['uom'] = unit;
              existing['price'] = price;
              existing['gst_rate'] = gstRate;
              existing['warranty_months'] = warranty;
              updatedCount++;
            } else {
              skippedCount++;
            }
            continue;
          }

          final inserted = await supabase.from('inventory_items').insert({
            'item_name': cleanItemName,
            'hsn_sac': hsn,
            'uom': unit,
            'price': price,
            'gst_rate': gstRate,
            'warranty_months': warranty,
          }).select('id, item_name, hsn_sac, uom, price, gst_rate, warranty_months').single();

          existingItemMap[lowerName] = Map<String, dynamic>.from(inserted);
          importedCount++;
        }
      }

      // Persist any updated product linked_items
      for (final prodId in modifiedProductIds) {
        final raw = productRawSpecs[prodId] ?? {};
        raw['linked_items'] = productLinkedItems[prodId] ?? [];
        await supabase.from('products').update({
          'base_specs': raw,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', prodId);
      }

      if (modifiedProductIds.isNotEmpty) {
        ref.invalidate(productsProvider);
      }

      if (importedCount > 0 || updatedCount > 0) {
        ref.invalidate(inventoryProvider);
      }

      // Dismiss loading dialog before showing result
      if (dialogShown && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogShown = false;
      }

      if (context.mounted) {
        final linkedMsg = modifiedProductIds.isNotEmpty
            ? ' Linked to ${modifiedProductIds.length} products.'
            : '';
        final updateMsg =
            updatedCount > 0 ? ', updated $updatedCount items' : '';
        final skipMsg =
            skippedCount > 0 ? ', skipped $skippedCount unchanged' : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Imported $importedCount items$updateMsg$skipMsg.$linkedMsg'),
            backgroundColor: (importedCount > 0 ||
                    updatedCount > 0 ||
                    modifiedProductIds.isNotEmpty)
                ? AppColors.success
                : Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (dialogShown && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogShown = false;
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Import Error: $e'),
              backgroundColor: AppColors.error),
        );
      }
    }
  }

  // ==========================================
  // TAB 3: SUPPLEMENTARY
  // ==========================================
  Widget _buildSupplementaryTab() {
    final suppAsync = ref.watch(supplementaryItemsProvider);

    return suppAsync.when(
      data: (items) {
        final filteredItems = items.where((item) {
          if (_suppSearchQuery.isEmpty) return true;
          return item.name
              .toLowerCase()
              .contains(_suppSearchQuery.toLowerCase());
        }).toList();

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              color: Colors.white,
              child: TextField(
                controller: _suppSearchController,
                decoration: InputDecoration(
                  hintText: 'Search supplementary terms...',
                  prefixIcon:
                      const Icon(Icons.search, color: AppColors.primary),
                  suffixIcon: _suppSearchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _suppSearchController.clear();
                            setState(() => _suppSearchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.background,
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                ),
                onChanged: (val) =>
                    setState(() => _suppSearchQuery = val.trim()),
              ),
            ),
            Expanded(
              child: filteredItems.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.list_alt_outlined,
                              size: 54, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          Text(
                            _suppSearchQuery.isEmpty
                                ? 'No supplementary items found.'
                                : 'No items matching "$_suppSearchQuery"',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              color: AppColors.textSecondary,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary),
                            onPressed: () =>
                                _showAddSupplementaryDialog(context, ref),
                            icon: const Icon(Icons.add, color: Colors.white),
                            label: const Text('Add Item',
                                style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      itemCount: filteredItems.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final item = filteredItems[index];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color:
                                      AppColors.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.add_task,
                                    color: AppColors.primary, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      item.name,
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        _buildBadge('Rate: ₹${item.rate}'),
                                        const SizedBox(width: 8),
                                        _buildBadge('GST: ${item.gstPercent}%'),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit,
                                    color: Colors.blueGrey, size: 20),
                                onPressed: () => _showEditSupplementaryDialog(
                                    context, ref, item),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete,
                                    color: AppColors.error, size: 20),
                                onPressed: () {
                                  showDialog(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Delete Item'),
                                      content: Text(
                                          'Are you sure you want to delete "${item.name}"?'),
                                      actions: [
                                        TextButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            child: const Text('Cancel')),
                                        TextButton(
                                          onPressed: () {
                                            Navigator.pop(ctx);
                                            ref
                                                .read(
                                                    supplementaryItemsServiceProvider)
                                                .deleteItem(item.id!);
                                          },
                                          child: const Text('Delete',
                                              style: TextStyle(
                                                  color: AppColors.error)),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
      loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary)),
      error: (e, _) => Center(child: Text('Error: $e')),
    );
  }

  void _showAddSupplementaryDialog(BuildContext context, WidgetRef ref) {
    final nameCtrl = TextEditingController();
    final rateCtrl = TextEditingController(text: '0');
    final gstCtrl = TextEditingController(text: '18.0');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Supplementary Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Term/Item Name'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: rateCtrl,
                decoration: const InputDecoration(labelText: 'Rate'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: gstCtrl,
                decoration: const InputDecoration(labelText: 'GST %'),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isNotEmpty) {
                try {
                  await ref.read(supplementaryItemsServiceProvider).addItem(
                        name: name,
                        rate: double.tryParse(rateCtrl.text) ?? 0.0,
                        gstPercent: double.tryParse(gstCtrl.text) ?? 18.0,
                      );
                  if (context.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Item added successfully'),
                          backgroundColor: AppColors.success),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text('Error: $e'),
                          backgroundColor: AppColors.error),
                    );
                  }
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showEditSupplementaryDialog(
      BuildContext context, WidgetRef ref, dynamic item) {
    final nameCtrl = TextEditingController(text: item.name);
    final rateCtrl = TextEditingController(text: item.rate.toString());
    final gstCtrl = TextEditingController(text: item.gstPercent.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Supplementary Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Term/Item Name'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: rateCtrl,
                decoration: const InputDecoration(labelText: 'Rate'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: gstCtrl,
                decoration: const InputDecoration(labelText: 'GST %'),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isNotEmpty) {
                try {
                  await ref.read(supplementaryItemsServiceProvider).updateItem(
                        id: item.id!,
                        name: name,
                        rate: double.tryParse(rateCtrl.text) ?? 0.0,
                        gstPercent: double.tryParse(gstCtrl.text) ?? 18.0,
                      );
                  if (context.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Item updated successfully'),
                          backgroundColor: AppColors.success),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text('Error: $e'),
                          backgroundColor: AppColors.error),
                    );
                  }
                }
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }
}
