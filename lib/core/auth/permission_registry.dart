// lib/core/auth/permission_registry.dart
//
// Exhaustive module-wise registry of every granular permission in IZYHEAT Sales App.
// Each permission maps to a sensible role-based default matching existing RoleAccess
// behavior, and can be explicitly overridden (allowed or blocked) per user by an
// Admin or Super Admin via the Access Control Panel.

import 'package:flutter/material.dart';
import '../models/profile.dart';
import '../models/user_role.dart';

enum PermissionRisk {
  standard,
  edit,
  destructive,
  elevated,
  adminOnly,
}

class PermissionKeys {
  // ── 1. Dashboard ──────────────────────────────────────────────
  static const String dashboardView = 'dashboard.view';
  static const String dashboardViewAnalytics = 'dashboard.view_analytics';
  static const String dashboardViewAllDeals = 'dashboard.view_all_deals';
  static const String dashboardViewProductInterests = 'dashboard.view_product_interests';

  // ── 2. CRM (Leads & Prospects) ────────────────────────────────
  static const String crmView = 'crm.view';
  static const String crmViewAll = 'crm.view_all';
  static const String crmCreateLead = 'crm.create_lead';
  static const String crmEditLead = 'crm.edit_lead';
  static const String crmDeleteLead = 'crm.delete_lead';
  static const String crmCreateProspect = 'crm.create_prospect';
  static const String crmEditProspect = 'crm.edit_prospect';
  static const String crmDeleteProspect = 'crm.delete_prospect';
  static const String crmConvertToCustomer = 'crm.convert_to_customer';
  static const String crmManageCommunications = 'crm.manage_communications';
  static const String crmViewLeaderboard = 'crm.view_leaderboard';
  static const String crmExport = 'crm.export';

  // ── 3. Customers ──────────────────────────────────────────────
  static const String customersView = 'customers.view';
  static const String customersViewAll = 'customers.view_all';
  static const String customersViewPersonalData = 'customers.view_personal_data';
  static const String customersCreate = 'customers.create';
  static const String customersEdit = 'customers.edit';
  static const String customersDelete = 'customers.delete';
  static const String customersRestore = 'customers.restore';
  static const String customersManageDocuments = 'customers.manage_documents';
  static const String customersAddOld = 'customers.add_old_customer';
  static const String customersExport = 'customers.export';

  // ── 4. Deals (Sales Pipelines) ────────────────────────────────
  static const String dealsView = 'deals.view';
  static const String dealsViewAll = 'deals.view_all';
  static const String dealsCreate = 'deals.create';
  static const String dealsEdit = 'deals.edit';
  static const String dealsDelete = 'deals.delete';
  static const String dealsHoldCancel = 'deals.hold_cancel';
  static const String dealsStepQuotation = 'deals.step_quotation';
  static const String dealsQuotationCreate = 'deals.quotation_create';
  static const String dealsQuotationEdit = 'deals.quotation_edit';
  static const String dealsQuotationApprove = 'deals.quotation_approve';
  static const String dealsQuotationConfirm = 'deals.quotation_confirm';
  static const String dealsStepSalesOrder = 'deals.step_sales_order';
  static const String dealsSalesOrderCreate = 'deals.sales_order_create';
  static const String dealsSalesOrderDelete = 'deals.sales_order_delete';
  static const String dealsDeliveryChallan = 'deals.delivery_challan';
  static const String dealsSiteTrack = 'deals.site_track';
  static const String dealsFactoryTrack = 'deals.factory_track';
  static const String dealsStepBoq = 'deals.step_boq';
  static const String dealsBoqCreate = 'deals.boq_create';
  static const String dealsBoqDelete = 'deals.boq_delete';
  static const String dealsStepFactoryOrder = 'deals.step_factory_order';
  static const String dealsFactoryOrderEdit = 'deals.factory_order_edit';
  static const String dealsStepPurchaseOrder = 'deals.step_purchase_order';
  static const String dealsPurchaseOrderEdit = 'deals.purchase_order_edit';
  static const String dealsNoc = 'deals.noc';
  static const String dealsAmc = 'deals.amc';
  static const String dealsWarranty = 'deals.warranty';
  static const String dealsExport = 'deals.export';

  // ── 5. Quotation Generator & Proposals ────────────────────────
  static const String qgView = 'qg.view';
  static const String qgCreateHeatPump = 'qg.create_heat_pump';
  static const String qgCreateBoomBarrier = 'qg.create_boom_barrier';
  static const String qgEdit = 'qg.edit';
  static const String qgDelete = 'qg.delete';
  static const String qgPreviewPdf = 'qg.preview_pdf';
  static const String qgSettings = 'qg.settings';
  static const String qgNocHub = 'qg.noc_hub';
  static const String qgNocBuilder = 'qg.noc_builder';
  static const String qgNocSettings = 'qg.noc_settings';

  // ── 6. BOQ Management ─────────────────────────────────────────
  static const String boqView = 'boq.view';
  static const String boqCreate = 'boq.create';
  static const String boqEdit = 'boq.edit';
  static const String boqDelete = 'boq.delete';
  static const String boqManageItems = 'boq.manage_items';
  static const String boqExport = 'boq.export';

  // ── 7. Factory & Purchase Queues ──────────────────────────────
  static const String factoryViewQueue = 'factory.view_queue';
  static const String factoryManageQueue = 'factory.manage_queue';
  static const String purchaseViewQueue = 'purchase.view_queue';
  static const String purchaseManageQueue = 'purchase.manage_queue';

  // ── 8. Installations ──────────────────────────────────────────
  static const String installationsView = 'installations.view';
  static const String installationsBook = 'installations.book';
  static const String installationsEdit = 'installations.edit';
  static const String installationsDelete = 'installations.delete';
  static const String installationsAssignTech = 'installations.assign_tech';
  static const String installationsViewHistory = 'installations.view_history';
  static const String installationsExport = 'installations.export';

  // ── 9. Complaints & Service ───────────────────────────────────
  static const String complaintsView = 'complaints.view';
  static const String complaintsBook = 'complaints.book';
  static const String complaintsEdit = 'complaints.edit';
  static const String complaintsDelete = 'complaints.delete';
  static const String complaintsAssignTech = 'complaints.assign_tech';
  static const String complaintsManageTechnicians = 'complaints.manage_technicians';
  static const String complaintsViewHistory = 'complaints.view_history';
  static const String complaintsLeaderboard = 'complaints.leaderboard';
  static const String complaintsErrorCodes = 'complaints.error_codes';
  static const String complaintsPartOrders = 'complaints.part_orders';
  static const String complaintsExport = 'complaints.export';

  // ── 10. AMC & Warranties ──────────────────────────────────────
  static const String amcView = 'amc.view';
  static const String amcCreate = 'amc.create';
  static const String amcEdit = 'amc.edit';
  static const String amcDelete = 'amc.delete';
  static const String amcServiceVisits = 'amc.service_visits';
  static const String amcWarrantyActivate = 'amc.warranty_activate';
  static const String amcManageSettings = 'amc.manage_settings';

  // ── 11. Finance & Project Manager ─────────────────────────────
  static const String pmView = 'pm.view';
  static const String pmCreateProject = 'pm.create_project';
  static const String pmEditProject = 'pm.edit_project';
  static const String pmDeleteProject = 'pm.delete_project';
  static const String pmLedger = 'pm.ledger';
  static const String pmExpenses = 'pm.expenses';
  static const String pmPaymentTerms = 'pm.payment_terms';
  static const String pmDailyTransactions = 'pm.daily_transactions';
  static const String pmCallingRecords = 'pm.calling_records';
  static const String pmChecklist = 'pm.checklist';
  static const String pmImportExport = 'pm.import_export';
  static const String pmSettings = 'pm.settings';

  // ── 12. Tasks, Reports & PDF Library ──────────────────────────
  static const String tasksDailyView = 'tasks.daily_view';
  static const String tasksDailyCreateEdit = 'tasks.daily_create_edit';
  static const String tasksDailyDelete = 'tasks.daily_delete';
  static const String tasksDailyExport = 'tasks.daily_export';
  static const String attendanceView = 'attendance.view';
  static const String tasksAssignedWorkView = 'tasks.assigned_work_view';
  static const String tasksAssignedWorkManage = 'tasks.assigned_work_manage';
  static const String reportsActivityView = 'reports.activity_view';
  static const String reportsCustomer360View = 'reports.customer_360_view';
  static const String reportsExportAll = 'reports.export_all';
  static const String pdfList = 'pdf.list';
  static const String pdfSearch = 'pdf.search';
  static const String pdfDelete = 'pdf.delete';

  // ── 13. Catalog & Inventory ───────────────────────────────────
  static const String catalogViewProducts = 'catalog.view_products';
  static const String catalogManageProducts = 'catalog.manage_products';
  static const String inventoryView = 'inventory.view';
  static const String inventoryManage = 'inventory.manage';

  // ── 14. Notifications ─────────────────────────────────────────
  static const String notificationsView = 'notifications.view';

  // ── 15. Admin Panel & System ──────────────────────────────────
  static const String adminPanelAccess = 'admin.panel_access';
  static const String adminManageUsers = 'admin.manage_users';
  static const String adminManageRoles = 'admin.manage_roles';
  static const String adminAccessControl = 'admin.access_control';
  static const String adminPdfTemplates = 'admin.pdf_templates';
  static const String adminCompanyHelpline = 'admin.company_helpline';
  static const String adminConfiguration = 'admin.configuration';
  static const String adminWhatsappLogs = 'admin.whatsapp_logs';
  static const String adminAppReleases = 'admin.app_releases';
}

class PermissionItem {
  final String key;
  final String label;
  final String description;
  final PermissionRisk risk;
  final bool superAdminOnly;
  final bool Function(List<UserRole> roles) defaultResolver;

  const PermissionItem({
    required this.key,
    required this.label,
    required this.description,
    this.risk = PermissionRisk.standard,
    this.superAdminOnly = false,
    required this.defaultResolver,
  });

  bool defaultForProfile(Profile? profile) {
    if (profile == null) return false;
    final roles = profile.roles.isNotEmpty ? profile.roles : [profile.primaryRole];
    return defaultResolver(roles);
  }
}

class PermissionModule {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final List<PermissionItem> permissions;

  const PermissionModule({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.permissions,
  });
}

// ── Role helpers for clean default resolvers ────────────────────
bool _isAdmin(List<UserRole> r) => r.any((e) => e.isAdminEquivalent);
bool _isSuperAdmin(List<UserRole> r) => r.contains(UserRole.superAdmin);
bool _hasAny(List<UserRole> r, List<UserRole> allowed) =>
    _isAdmin(r) || r.any((e) => allowed.contains(e));
bool _isManagerOnly(List<UserRole> r) =>
    r.contains(UserRole.manager) && !_isAdmin(r);
bool _canWrite(List<UserRole> r, List<UserRole> allowed) =>
    _isAdmin(r) || (!_isManagerOnly(r) && r.any((e) => allowed.contains(e)));

class PermissionRegistry {
  PermissionRegistry._();

  static final List<PermissionModule> modules = [
    // ────────────────────────────────────────────────────────────
    // 1. DASHBOARD
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'dashboard',
      title: 'Dashboard',
      subtitle: 'Home overview, KPI analytics, recent deals & product interests',
      icon: Icons.dashboard_outlined,
      accentColor: const Color(0xFF4F46E5),
      permissions: [
        PermissionItem(
          key: PermissionKeys.dashboardView,
          label: 'View Dashboard',
          description: 'Access the home dashboard screen after sign-in.',
          defaultResolver: (r) => r.any((e) => e != UserRole.customer),
        ),
        PermissionItem(
          key: PermissionKeys.dashboardViewAnalytics,
          label: 'View Revenue & KPI Charts',
          description: 'See revenue totals, conversion trends, and analytics widgets.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.dashboardViewAllDeals,
          label: 'View All Recent Deals',
          description: 'See company-wide recent deals on dashboard rather than only own.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dashboardViewProductInterests,
          label: 'View Product Interests',
          description: 'Open Product Interests & customer inquiry screen.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 2. CRM
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'crm',
      title: 'CRM (Leads & Prospects)',
      subtitle: 'Leads, prospects, follow-ups, conversions & CRM leaderboard',
      icon: Icons.trending_up_outlined,
      accentColor: const Color(0xFF8B5CF6),
      permissions: [
        PermissionItem(
          key: PermissionKeys.crmView,
          label: 'View CRM Module',
          description: 'Show CRM group in sidebar and allow opening CRM dashboard.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.salesHead, UserRole.sales, UserRole.crmStaff]),
        ),
        PermissionItem(
          key: PermissionKeys.crmViewAll,
          label: 'View All Leads & Prospects',
          description: 'See leads/prospects owned by any user instead of only own/assigned.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmCreateLead,
          label: 'Create Lead',
          description: 'Add new leads inside the CRM module.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.crmStaff, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmEditLead,
          label: 'Edit Lead',
          description: 'Modify lead details, status, and follow-up information.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.crmStaff, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmDeleteLead,
          label: 'Delete Lead',
          description: 'Permanently remove leads from CRM.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.crmCreateProspect,
          label: 'Create Prospect',
          description: 'Add new prospects to the CRM pipeline.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.crmStaff, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmEditProspect,
          label: 'Edit Prospect',
          description: 'Update prospect details, stage, and requirements.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.crmStaff, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmDeleteProspect,
          label: 'Delete Prospect',
          description: 'Permanently delete prospect records.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.crmConvertToCustomer,
          label: 'Convert to Customer',
          description: 'Convert a qualified lead or prospect into a customer record.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.crmStaff]),
        ),
        PermissionItem(
          key: PermissionKeys.crmManageCommunications,
          label: 'Log Communications & Notes',
          description: 'Add calls, WhatsApp logs, meetings, and remarks on leads/prospects.',
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.crmStaff, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmViewLeaderboard,
          label: 'View CRM Leaderboard',
          description: 'View team performance rankings inside CRM.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.sales, UserRole.crmStaff, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.crmExport,
          label: 'Export CRM PDF / Reports',
          description: 'Download or share CRM PDF summaries and exports.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 3. CUSTOMERS
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'customers',
      title: 'Customers',
      subtitle: 'Customer directory, personal info, documents & legacy records',
      icon: Icons.people_outline,
      accentColor: const Color(0xFF0EA5E9),
      permissions: [
        PermissionItem(
          key: PermissionKeys.customersView,
          label: 'View Customers Module',
          description: 'Show Customers menu item and allow browsing customer list.',
          defaultResolver: (r) => _hasAny(r, [
            UserRole.manager,
            UserRole.salesHead,
            UserRole.serviceHead,
            UserRole.sales,
            UserRole.crmStaff,
            UserRole.accounts,
            UserRole.installation,
            UserRole.technician,
          ]),
        ),
        PermissionItem(
          key: PermissionKeys.customersViewAll,
          label: 'View All Customers',
          description: 'View all customers instead of only assigned customers.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.customersViewPersonalData,
          label: 'View Contact & Personal Data',
          description: 'Reveal phone numbers, emails, and full personal address details.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.sales, UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.customersCreate,
          label: 'Create Customer Directly',
          description: 'Add a new customer directly (bypassing CRM conversion).',
          risk: PermissionRisk.elevated,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.customersEdit,
          label: 'Edit Customer Details',
          description: 'Modify customer name, firm profile, address, and metadata.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.customersDelete,
          label: 'Delete / Archive Customer',
          description: 'Archive or delete customer records.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.customersRestore,
          label: 'Restore Archived Customer',
          description: 'Restore previously archived customers back to active list.',
          risk: PermissionRisk.elevated,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.customersManageDocuments,
          label: 'Manage Supporting Documents',
          description: 'Upload, view, and delete KYC / supporting documents for customers.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales, UserRole.accounts, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.customersAddOld,
          label: 'Add Old / Legacy Customer',
          description: 'Access the Add Old Customer utility in Admin tools.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.customersExport,
          label: 'Export Customer Data',
          description: 'Export customer list or individual customer profiles to PDF/Excel.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead, UserRole.accounts]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 4. DEALS (SALES PIPELINES) — EXTRA GRANULAR
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'deals',
      title: 'Deals (Sales Pipelines)',
      subtitle: 'Complete step-by-step control: Quotation, Sales Order, BOQ, Delivery Challan, Factory & Purchase',
      icon: Icons.handshake_outlined,
      accentColor: const Color(0xFF06B6D4),
      permissions: [
        PermissionItem(
          key: PermissionKeys.dealsView,
          label: 'View Deals Module',
          description: 'Show Deals menu item and allow opening the pipelines list.',
          defaultResolver: (r) => _hasAny(r, [
            UserRole.manager,
            UserRole.salesHead,
            UserRole.sales,
            UserRole.serviceHead,
            UserRole.installation,
            UserRole.factory,
            UserRole.purchase,
            UserRole.boq,
          ]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsViewAll,
          label: 'View All Deals (All Stages)',
          description: 'See every deal across all stages instead of stage-restricted view.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsCreate,
          label: 'Create New Deal',
          description: 'Start a new sales pipeline / deal for a customer.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsEdit,
          label: 'Edit Deal Details',
          description: 'Update deal metadata, notes, and configuration.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsDelete,
          label: 'Delete Deal Permanently',
          description: 'Permanently delete a deal and all linked records.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.dealsHoldCancel,
          label: 'Hold / Suspend / Cancel Deal',
          description: 'Put a deal on hold, suspend it, or cancel it.',
          risk: PermissionRisk.destructive,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead]),
        ),
        // Quotation step
        PermissionItem(
          key: PermissionKeys.dealsStepQuotation,
          label: 'Allow Quotation Step',
          description: 'View and open the Quotation step inside a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.sales, UserRole.serviceHead, UserRole.boq]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsQuotationCreate,
          label: 'Create / Submit Quotation',
          description: 'Create new deal quotations and submit them for approval.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsQuotationEdit,
          label: 'Edit Quotation',
          description: 'Modify line items, pricing, and terms on a deal quotation.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsQuotationApprove,
          label: 'Approve / Reject Quotation',
          description: 'Approve or reject quotations pending approval.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsQuotationConfirm,
          label: 'Confirm Quotation',
          description: 'Mark an approved quotation as confirmed to advance the deal.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead, UserRole.serviceHead]),
        ),
        // Sales Order & Delivery Challan
        PermissionItem(
          key: PermissionKeys.dealsStepSalesOrder,
          label: 'Allow Sales Order Step',
          description: 'View and open the Sales Order step inside a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.sales, UserRole.serviceHead, UserRole.boq]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsSalesOrderCreate,
          label: 'Create / Edit Sales Order',
          description: 'Create, edit, and update sales order details & payment terms.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.sales, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsSalesOrderDelete,
          label: 'Delete Sales Order',
          description: 'Delete a sales order from a deal.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.dealsDeliveryChallan,
          label: 'Generate Delivery Challan',
          description: 'Create, preview, and download Delivery Challan PDFs.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsSiteTrack,
          label: 'Manage Site Track (Ready / Dispatched)',
          description: 'Update site material ready and dispatch tracking statuses.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsFactoryTrack,
          label: 'Manage Factory Track (Ready / Dispatched)',
          description: 'Update factory material ready and dispatch tracking statuses.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.factory]),
        ),
        // BOQ step
        PermissionItem(
          key: PermissionKeys.dealsStepBoq,
          label: 'Allow BOQ Step in Deal',
          description: 'View and open the BOQ step inside a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.boq, UserRole.salesHead, UserRole.sales, UserRole.factory]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsBoqCreate,
          label: 'Create / Edit Deal BOQ',
          description: 'Add or modify Bill of Quantities entries for a deal.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.boq, UserRole.serviceHead, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsBoqDelete,
          label: 'Delete Deal BOQ',
          description: 'Delete a BOQ record linked to a deal.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        // Factory Order step
        PermissionItem(
          key: PermissionKeys.dealsStepFactoryOrder,
          label: 'Allow Factory Order Step',
          description: 'View and open the Factory Order step inside a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.factory, UserRole.salesHead, UserRole.serviceHead, UserRole.boq]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsFactoryOrderEdit,
          label: 'Create / Edit Factory Order',
          description: 'Submit or update factory order specifications and status.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.factory, UserRole.salesHead]),
        ),
        // Purchase Order step
        PermissionItem(
          key: PermissionKeys.dealsStepPurchaseOrder,
          label: 'Allow Purchase Order Step',
          description: 'View and open the Purchase Order step inside a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.purchase, UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsPurchaseOrderEdit,
          label: 'Create / Edit Purchase Order',
          description: 'Create or modify purchase order items and status.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.purchase, UserRole.salesHead]),
        ),
        // Extras
        PermissionItem(
          key: PermissionKeys.dealsNoc,
          label: 'Access / Generate NOC',
          description: 'Open NOC certificate generator and download NOC from a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.salesHead, UserRole.sales, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsAmc,
          label: 'Setup / View AMC from Deal',
          description: 'Create or inspect AMC contracts directly from a deal.',
          defaultResolver: (r) => _hasAny(r, [UserRole.serviceHead, UserRole.salesHead, UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsWarranty,
          label: 'Activate / View Warranty Card',
          description: 'Open and activate warranty cards from a completed deal.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _hasAny(r, [UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.dealsExport,
          label: 'Export Deal PDFs & Documents',
          description: 'Download quotation, SO, BOQ, FO, and PO PDFs from deals.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead, UserRole.sales, UserRole.boq, UserRole.factory, UserRole.purchase]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 5. QUOTATION GENERATOR & NOC
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'quotation_generator',
      title: 'Quotation Generator & NOC',
      subtitle: 'Heat pump & boom barrier proposals, drafts, pricing & NOC builder',
      icon: Icons.request_quote_outlined,
      accentColor: const Color(0xFF10B981),
      permissions: [
        PermissionItem(
          key: PermissionKeys.qgView,
          label: 'View Quotation Generator Hub',
          description: 'Show Quotations menu item and open proposal history.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.sales, UserRole.serviceHead, UserRole.boq]),
        ),
        PermissionItem(
          key: PermissionKeys.qgCreateHeatPump,
          label: 'Create Heat Pump / Tank Proposal',
          description: 'Build new heat pump, all-in-one, or tank proposals.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales]),
        ),
        PermissionItem(
          key: PermissionKeys.qgCreateBoomBarrier,
          label: 'Create Boom Barrier Proposal',
          description: 'Build new boom barrier proposals.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales]),
        ),
        PermissionItem(
          key: PermissionKeys.qgEdit,
          label: 'Edit Proposals & Drafts',
          description: 'Edit existing quotation generator drafts and revisions.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.sales]),
        ),
        PermissionItem(
          key: PermissionKeys.qgDelete,
          label: 'Delete Proposals & Drafts',
          description: 'Delete saved proposals or quotation drafts.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.qgPreviewPdf,
          label: 'Preview & Share Proposal PDF',
          description: 'Render, download, and share generated quotation PDFs.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.sales, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.qgSettings,
          label: 'Quotation Generator Settings',
          description: 'Modify pricing templates, tank specs, and company proposal settings.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.qgNocHub,
          label: 'Access NOC Hub',
          description: 'Browse existing NOC certificates and history.',
          defaultResolver: (r) => _hasAny(r, [UserRole.salesHead, UserRole.sales, UserRole.serviceHead, UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.qgNocBuilder,
          label: 'Create / Edit NOC Documents',
          description: 'Generate new NOC certificates using the NOC builder.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.qgNocSettings,
          label: 'NOC Certificate Settings',
          description: 'Manage NOC signatures, profiles, and certificate templates.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 6. BOQ MANAGEMENT
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'boq',
      title: 'BOQ Management',
      subtitle: 'Bill of Quantities records, master BOQ items & exports',
      icon: Icons.format_list_bulleted_outlined,
      accentColor: const Color(0xFFEC4899),
      permissions: [
        PermissionItem(
          key: PermissionKeys.boqView,
          label: 'View BOQ Module',
          description: 'Open BOQ dashboard and view BOQ lists.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.boq, UserRole.salesHead, UserRole.sales, UserRole.factory]),
        ),
        PermissionItem(
          key: PermissionKeys.boqCreate,
          label: 'Create BOQ',
          description: 'Create new Bill of Quantities documents.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.boq, UserRole.serviceHead, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.boqEdit,
          label: 'Edit BOQ',
          description: 'Update quantities, specs, and notes inside BOQs.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.boq, UserRole.serviceHead, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.boqDelete,
          label: 'Delete BOQ',
          description: 'Delete existing BOQ records.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.boqManageItems,
          label: 'Manage Master BOQ Items',
          description: 'Add, edit, or remove master BOQ catalog items.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.boq, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.boqExport,
          label: 'Export / Print BOQ PDF',
          description: 'Export BOQ sheets as PDF files.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.boq, UserRole.salesHead, UserRole.factory]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 7. FACTORY & PURCHASE QUEUES
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'operations',
      title: 'Factory & Purchase Queues',
      subtitle: 'Manufacturing queue and procurement order queues',
      icon: Icons.precision_manufacturing_outlined,
      accentColor: const Color(0xFFF59E0B),
      permissions: [
        PermissionItem(
          key: PermissionKeys.factoryViewQueue,
          label: 'View Factory Queue',
          description: 'See pending and active factory orders in the queue.',
          defaultResolver: (r) => _hasAny(r, [UserRole.factory, UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.factoryManageQueue,
          label: 'Update Factory Order Status',
          description: 'Move factory orders through manufacturing and dispatch stages.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.factory]),
        ),
        PermissionItem(
          key: PermissionKeys.purchaseViewQueue,
          label: 'View Purchase Queue',
          description: 'See pending and active purchase orders in the queue.',
          defaultResolver: (r) => _hasAny(r, [UserRole.purchase, UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.purchaseManageQueue,
          label: 'Update Purchase Order Status',
          description: 'Process, update, and complete purchase orders.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.purchase]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 8. INSTALLATIONS
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'installations',
      title: 'Installations',
      subtitle: 'Booking, technician assignment, tracking & installation history',
      icon: Icons.build_outlined,
      accentColor: const Color(0xFF0284C7),
      permissions: [
        PermissionItem(
          key: PermissionKeys.installationsView,
          label: 'View Installations Module',
          description: 'Show Installations in sidebar and allow opening dashboard/list.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.installation, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.installationsBook,
          label: 'Book New Installation',
          description: 'Create new installation jobs for customers.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.installation, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.installationsEdit,
          label: 'Edit Installation Details',
          description: 'Update job status, site details, and completion notes.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.installation]),
        ),
        PermissionItem(
          key: PermissionKeys.installationsDelete,
          label: 'Delete Installation',
          description: 'Permanently delete installation records.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.installationsAssignTech,
          label: 'Assign Technicians',
          description: 'Assign or reassign field technicians to installations.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.installation]),
        ),
        PermissionItem(
          key: PermissionKeys.installationsViewHistory,
          label: 'View Installation History',
          description: 'Access completed installation logs and archives.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.installation, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.installationsExport,
          label: 'Export Installation PDF',
          description: 'Download installation completion certificates and reports.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.installation, UserRole.salesHead]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 9. COMPLAINTS & SERVICE
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'complaints',
      title: 'Complaints & Service',
      subtitle: 'Ticket booking, technician dispatch, part orders & error codes',
      icon: Icons.support_agent_outlined,
      accentColor: const Color(0xFF3B82F6),
      permissions: [
        PermissionItem(
          key: PermissionKeys.complaintsView,
          label: 'View Complaints Module',
          description: 'Show Complaints in sidebar and allow viewing complaint tickets.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.complaints]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsBook,
          label: 'Book New Complaint',
          description: 'Log new service complaints and tickets.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.complaints]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsEdit,
          label: 'Edit Complaint Details',
          description: 'Update complaint status, remarks, and resolution info.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.complaints]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsDelete,
          label: 'Delete Complaint',
          description: 'Permanently delete complaint tickets.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.complaintsAssignTech,
          label: 'Assign Technicians',
          description: 'Dispatch or reassign technicians to service tickets.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.complaints]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsManageTechnicians,
          label: 'Manage Technicians List',
          description: 'View, add, edit, or deactivate field technicians.',
          risk: PermissionRisk.elevated,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.complaintsViewHistory,
          label: 'View Service History',
          description: 'Browse resolved complaints and historical tickets.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.complaints]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsLeaderboard,
          label: 'View Complaints Leaderboard',
          description: 'See technician resolution speed & performance leaderboard.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.complaints]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsErrorCodes,
          label: 'Configure Error Codes',
          description: 'Add, edit, or remove diagnostic error codes.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsPartOrders,
          label: 'Manage Part Orders',
          description: 'Request, track, and update spare part orders for complaints.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.complaints, UserRole.purchase]),
        ),
        PermissionItem(
          key: PermissionKeys.complaintsExport,
          label: 'Export Complaint PDF',
          description: 'Download complaint service slips and reports.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.complaints]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 10. AMC & WARRANTIES
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'amc',
      title: 'AMC & Warranties',
      subtitle: 'Annual maintenance contracts, service visits & warranty cards',
      icon: Icons.verified_user_outlined,
      accentColor: const Color(0xFF14B8A6),
      permissions: [
        PermissionItem(
          key: PermissionKeys.amcView,
          label: 'View AMC Module',
          description: 'Show AMC in sidebar and allow viewing contract list.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.installation, UserRole.complaints, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.amcCreate,
          label: 'Create / Setup AMC Contract',
          description: 'Set up new Annual Maintenance Contracts.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.amcEdit,
          label: 'Edit AMC Contract',
          description: 'Update AMC dates, plans, and customer details.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.amcDelete,
          label: 'Delete AMC Contract',
          description: 'Permanently remove an AMC contract.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.amcServiceVisits,
          label: 'Log / Manage Service Visits',
          description: 'Create and update scheduled AMC service visit logs.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.complaints, UserRole.installation]),
        ),
        PermissionItem(
          key: PermissionKeys.amcWarrantyActivate,
          label: 'Activate Warranty Cards',
          description: 'Activate official product warranty cards for customers.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.amcManageSettings,
          label: 'Manage AMC Plans & Settings',
          description: 'Configure global AMC pricing tiers and terms.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 11. FINANCE & PROJECT MANAGER
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'project_manager',
      title: 'Finance & Project Manager',
      subtitle: 'Projects, ledgers, expenses, payment terms & daily transactions',
      icon: Icons.account_balance_wallet_outlined,
      accentColor: const Color(0xFF005CE6),
      permissions: [
        PermissionItem(
          key: PermissionKeys.pmView,
          label: 'View Finance / Projects Module',
          description: 'Show Finance group in sidebar and access Projects dashboard.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmCreateProject,
          label: 'Create Project',
          description: 'Add new projects in the Finance / PM workspace.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmEditProject,
          label: 'Edit Project',
          description: 'Modify project fields, status, and financial metadata.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmDeleteProject,
          label: 'Delete Project',
          description: 'Permanently delete a project and its entries.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.pmLedger,
          label: 'Manage Ledger Entries',
          description: 'View, add, edit, and reconcile customer ledger entries.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmExpenses,
          label: 'Manage Expenses',
          description: 'Record and update project expenses.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmPaymentTerms,
          label: 'Manage Payment Terms',
          description: 'Configure and update payment milestone terms.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmDailyTransactions,
          label: 'Daily Transaction Entry',
          description: 'Access and record daily financial transactions.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmCallingRecords,
          label: 'Manage Calling Records & Remarks',
          description: 'Log payment follow-up calls and work remarks.',
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmChecklist,
          label: 'Manage SWH Checklist',
          description: 'Check off and edit project SWH checklist items.',
          defaultResolver: (r) => _canWrite(r, [UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.pmImportExport,
          label: 'Import / Export Excel & PDF',
          description: 'Bulk import Excel sheets and export PM PDF/Excel reports.',
          risk: PermissionRisk.elevated,
          defaultResolver: (r) => _hasAny(r, [UserRole.accounts, UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.pmSettings,
          label: 'Manage PM Settings & Dropdowns',
          description: 'Edit transaction purposes, companies, and PM settings.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 12. TASKS, REPORTS & PDF LIBRARY
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'reports',
      title: 'Tasks, Reports & PDF Library',
      subtitle: 'Daily tasks, assigned work, activity/360 reports & PDF library',
      icon: Icons.analytics_outlined,
      accentColor: const Color(0xFF6366F1),
      permissions: [
        PermissionItem(
          key: PermissionKeys.tasksDailyView,
          label: 'View Daily Tasks',
          description: 'Open Daily Tasks screen from Reports & Analytics.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.salesHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.tasksDailyCreateEdit,
          label: 'Create / Edit Daily Tasks',
          description: 'Add new daily tasks and update task statuses.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.serviceHead, UserRole.salesHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.tasksDailyDelete,
          label: 'Delete Daily Tasks',
          description: 'Remove daily task entries.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.tasksDailyExport,
          label: 'Export Daily Tasks',
          description: 'Export daily tasks to Excel or PDF.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.salesHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.attendanceView,
          label: 'Attendance',
          description: 'Open attendance, record office punches and view personal reports.',
          defaultResolver: (r) => r.any((e) => e != UserRole.customer),
        ),
        PermissionItem(
          key: PermissionKeys.tasksAssignedWorkView,
          label: 'View Assigned Work',
          description: 'Access the Assigned Work tracker.',
          defaultResolver: (r) => r.any((e) => e != UserRole.customer),
        ),
        PermissionItem(
          key: PermissionKeys.tasksAssignedWorkManage,
          label: 'Create / Assign / Edit Work',
          description: 'Assign tasks to staff members and manage statuses.',
          risk: PermissionRisk.edit,
          defaultResolver: (r) => _canWrite(r, [UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.reportsActivityView,
          label: "View Today's Activity Report",
          description: 'Open user activity and daily work report.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.salesHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.reportsCustomer360View,
          label: 'View Customer 360 Report',
          description: 'Open full Customer 360 lifecycle report.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.salesHead, UserRole.accounts]),
        ),
        PermissionItem(
          key: PermissionKeys.reportsExportAll,
          label: 'Export All Reports',
          description: 'Download PDF and Excel exports across reporting screens.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.serviceHead, UserRole.salesHead]),
        ),
        PermissionItem(
          key: PermissionKeys.pdfList,
          label: 'PDF Library — List PDFs',
          description: 'Browse all generated PDFs inside the PDF Library hub.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.pdfSearch,
          label: 'PDF Library — Search PDF',
          description: 'Search and filter generated PDF documents.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager, UserRole.salesHead, UserRole.serviceHead]),
        ),
        PermissionItem(
          key: PermissionKeys.pdfDelete,
          label: 'Delete PDFs from Library',
          description: 'Permanently delete stored PDF documents.',
          risk: PermissionRisk.destructive,
          defaultResolver: _isAdmin,
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 13. CATALOG & INVENTORY
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'catalog',
      title: 'Catalog & Inventory',
      subtitle: 'Product catalog, stock levels & warehouse inventory',
      icon: Icons.inventory_2_outlined,
      accentColor: const Color(0xFFD97706),
      permissions: [
        PermissionItem(
          key: PermissionKeys.catalogViewProducts,
          label: 'View Product Catalog',
          description: 'Browse the product catalog list and specifications.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.catalogManageProducts,
          label: 'Add / Edit / Delete Products',
          description: 'Modify the product catalog (subject to global product lock).',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.inventoryView,
          label: 'View Inventory',
          description: 'See stock counts and warehouse inventory items.',
          defaultResolver: (r) => _hasAny(r, [UserRole.manager]),
        ),
        PermissionItem(
          key: PermissionKeys.inventoryManage,
          label: 'Add / Edit / Delete Inventory',
          description: 'Modify inventory items and stock quantities.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 14. NOTIFICATIONS
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'notifications',
      title: 'Alerts & Notifications',
      subtitle: 'In-app alerts and notification center access',
      icon: Icons.notifications_outlined,
      accentColor: const Color(0xFF64748B),
      permissions: [
        PermissionItem(
          key: PermissionKeys.notificationsView,
          label: 'View Alerts & Notifications',
          description: 'Show notification bell and Alerts & Notifications screen.',
          defaultResolver: (r) => !r.contains(UserRole.accounts) || _hasAny(r, [UserRole.manager]),
        ),
      ],
    ),

    // ────────────────────────────────────────────────────────────
    // 15. ADMIN PANEL & SYSTEM
    // ────────────────────────────────────────────────────────────
    PermissionModule(
      id: 'admin',
      title: 'Admin Panel & System',
      subtitle: 'User management, roles, access control, templates & system settings',
      icon: Icons.admin_panel_settings_outlined,
      accentColor: const Color(0xFF312E81),
      permissions: [
        PermissionItem(
          key: PermissionKeys.adminPanelAccess,
          label: 'Access Admin Panel',
          description: 'Open the Admin Panel workspace.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminManageUsers,
          label: 'Manage Staff Users',
          description: 'Create, edit, reset passwords, and deactivate staff accounts.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminManageRoles,
          label: 'Edit User Roles',
          description: 'Assign or change roles on user accounts.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminAccessControl,
          label: 'Manage Access Control Panel',
          description: 'Open and modify per-user granular access permissions.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminPdfTemplates,
          label: 'Manage PDF Templates',
          description: 'Edit branding, headers, footers, and terms for PDFs.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminCompanyHelpline,
          label: 'Manage Company Helpline',
          description: 'Edit support phone numbers and helpline details.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminConfiguration,
          label: 'Global App Configuration',
          description: 'Control product-add lock and global system switches.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminWhatsappLogs,
          label: 'View WhatsApp Logs',
          description: 'Inspect outgoing WhatsApp notifications and OTP logs.',
          risk: PermissionRisk.adminOnly,
          defaultResolver: _isAdmin,
        ),
        PermissionItem(
          key: PermissionKeys.adminAppReleases,
          label: 'Manage App Releases',
          description: 'Publish and force app updates (Super Admin only).',
          risk: PermissionRisk.adminOnly,
          superAdminOnly: true,
          defaultResolver: _isSuperAdmin,
        ),
      ],
    ),
  ];

  static final Map<String, PermissionItem> _byKey = {
    for (final module in modules)
      for (final item in module.permissions) item.key: item,
  };

  static int get totalPermissionCount => _byKey.length;

  static PermissionItem? findByKey(String key) => _byKey[key];

  static bool defaultFor(String key, Profile? profile) {
    final item = _byKey[key];
    if (item == null || profile == null) return false;
    return item.defaultForProfile(profile);
  }
}
