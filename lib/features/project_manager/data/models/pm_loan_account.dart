// lib/features/project_manager/data/models/pm_loan_account.dart

class PmLoanTypes {
  static const List<String> acTypes = [
    'Loan',
    'Loan CC',
    'OD',
  ];

  static const List<String> firms = [
    'Solar',
    'Trading',
  ];

  static const List<String> all = [
    'Auto Loan',
    'Business Loan',
    'Home Loan',
    'LAP',
    'TL',
    'CC',
    'Term Loan',
    'Working Capital (WCDL)',
    'Cash Credit (CC)',
    'Overdraft (OD)',
    'Vehicle / Machinery Loan',
    'Unsecured / Director Loan',
  ];

  static const List<String> rateTypes = ['Fixed', 'Floating'];

  static const List<String> statuses = ['Active', 'Closed', 'Foreclosed'];

  static const List<String> entryTypes = [
    'EMI Payment',
    'Part-Payment / Prepayment',
    'Interest Debit',
    'Processing / Documentation Fee',
    'Bounce / Penal / Late Charge',
    'Foreclosure Settlement',
    'Disbursal (Credit)',
  ];

  static const List<String> paymentModes = [
    'Auto-Debit / NACH',
    'RTGS / NEFT',
    'UPI',
    'Cheque',
    'Cash',
    'Bank Transfer',
  ];
}

class PmLoanTransaction {
  final String id;
  final String loanAccountId;
  final DateTime date;
  final String entryType;
  final int? emiNumber;
  final double totalAmount;
  final double principalAmount;
  final double interestAmount;
  final double otherCharges;
  final String paymentMode;
  final String? paidFromAccount;
  final String? referenceNo;
  final String? particulars;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const PmLoanTransaction({
    required this.id,
    required this.loanAccountId,
    required this.date,
    required this.entryType,
    this.emiNumber,
    required this.totalAmount,
    this.principalAmount = 0,
    this.interestAmount = 0,
    this.otherCharges = 0,
    this.paymentMode = 'Auto-Debit / NACH',
    this.paidFromAccount,
    this.referenceNo,
    this.particulars,
    required this.createdAt,
    this.updatedAt,
  });

  bool get isDisbursal => entryType == 'Disbursal (Credit)';

  factory PmLoanTransaction.fromJson(Map<String, dynamic> json) {
    return PmLoanTransaction(
      id: json['id']?.toString() ?? '',
      loanAccountId: json['loan_account_id']?.toString() ?? '',
      date: json['date'] != null
          ? DateTime.tryParse(json['date'].toString()) ?? DateTime.now()
          : DateTime.now(),
      entryType: json['entry_type']?.toString() ?? 'EMI Payment',
      emiNumber: (json['emi_number'] as num?)?.toInt(),
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
      principalAmount: (json['principal_amount'] as num?)?.toDouble() ?? 0.0,
      interestAmount: (json['interest_amount'] as num?)?.toDouble() ?? 0.0,
      otherCharges: (json['other_charges'] as num?)?.toDouble() ?? 0.0,
      paymentMode: json['payment_mode']?.toString() ?? 'Auto-Debit / NACH',
      paidFromAccount: json['paid_from_account']?.toString(),
      referenceNo: json['reference_no']?.toString(),
      particulars: json['particulars']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'loan_account_id': loanAccountId,
        'date': date.toIso8601String().split('T').first,
        'entry_type': entryType,
        'emi_number': emiNumber,
        'total_amount': totalAmount,
        'principal_amount': principalAmount,
        'interest_amount': interestAmount,
        'other_charges': otherCharges,
        'payment_mode': paymentMode,
        'paid_from_account': paidFromAccount,
        'reference_no': referenceNo,
        'particulars': particulars,
      };
}

class PmLoanAccount {
  final String id;
  final String companyId;
  final String accountName;
  final String lenderName;
  final String? branch;
  final String? loanAccountNumber;
  final String loanType;
  final String acType;
  final double sanctionedAmount;
  final DateTime? sanctionDate;
  final double totalRecovery;
  final String? firmName;
  final String? submissionAtBank;
  final String? emailId;
  final String? statementStatus;
  final double disbursedAmount;
  final double interestRate;
  final String rateType;
  final int tenureMonths;
  final double emiAmount;
  final DateTime? disbursalDate;
  final DateTime? emiStartDate;
  final int? dueDay;
  final DateTime? maturityDate;
  final String status;
  final String? notes;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<PmLoanTransaction> transactions;

  const PmLoanAccount({
    required this.id,
    required this.companyId,
    required this.accountName,
    required this.lenderName,
    this.branch,
    this.loanAccountNumber,
    this.loanType = 'Term Loan',
    this.acType = 'Loan',
    this.sanctionedAmount = 0,
    this.sanctionDate,
    this.totalRecovery = 0,
    this.firmName,
    this.submissionAtBank,
    this.emailId,
    this.statementStatus,
    this.disbursedAmount = 0,
    this.interestRate = 0,
    this.rateType = 'Fixed',
    this.tenureMonths = 0,
    this.emiAmount = 0,
    this.disbursalDate,
    this.emiStartDate,
    this.dueDay,
    this.maturityDate,
    this.status = 'Active',
    this.notes,
    required this.createdAt,
    this.updatedAt,
    this.transactions = const [],
  });

  double get baseDisbursed =>
      disbursedAmount > 0 ? disbursedAmount : sanctionedAmount;

  double get additionalDisbursals => transactions
      .where((t) => t.isDisbursal)
      .fold(0.0, (sum, t) => sum + t.totalAmount);

  double get totalDisbursed => baseDisbursed + additionalDisbursals;

  double get totalPrincipalPaid => transactions
      .where((t) => !t.isDisbursal)
      .fold(0.0, (sum, t) => sum + t.principalAmount);

  double get totalInterestPaid => transactions
      .where((t) => !t.isDisbursal)
      .fold(0.0, (sum, t) => sum + t.interestAmount);

  double get totalOtherCharges => transactions
      .where((t) => !t.isDisbursal)
      .fold(0.0, (sum, t) => sum + t.otherCharges);

  double get totalDebited => transactions
      .where((t) => !t.isDisbursal)
      .fold(0.0, (sum, t) => sum + t.totalAmount);

  double get outstandingBalance =>
      (totalDisbursed - totalPrincipalPaid).clamp(0.0, double.infinity);

  double get repaymentProgress =>
      totalDisbursed > 0 ? (totalPrincipalPaid / totalDisbursed).clamp(0.0, 1.0) : 0.0;

  int get emisPaid =>
      transactions.where((t) => t.entryType == 'EMI Payment').length;

  int get remainingEmis =>
      tenureMonths > 0 ? (tenureMonths - emisPaid).clamp(0, tenureMonths) : 0;

  DateTime? get nextEmiDate {
    if (status != 'Active' || dueDay == null || dueDay! < 1 || dueDay! > 31) {
      return null;
    }
    final now = DateTime.now();
    final safeDay = dueDay!.clamp(1, 28);
    var candidate = DateTime(now.year, now.month, safeDay);
    if (candidate.isBefore(DateTime(now.year, now.month, now.day))) {
      candidate = DateTime(now.year, now.month + 1, safeDay);
    }
    return candidate;
  }

  factory PmLoanAccount.fromJson(
    Map<String, dynamic> json, {
    List<PmLoanTransaction> transactions = const [],
  }) {
    return PmLoanAccount(
      id: json['id']?.toString() ?? '',
      companyId: json['company_id']?.toString() ?? 'insiya-solar',
      accountName: json['account_name']?.toString() ?? '',
      lenderName: json['lender_name']?.toString() ?? '',
      branch: json['branch']?.toString(),
      loanAccountNumber: json['loan_account_number']?.toString(),
      loanType: json['loan_type']?.toString() ?? 'Term Loan',
      acType: (json['ac_type']?.toString() ?? '').trim().isNotEmpty
          ? json['ac_type'].toString().trim()
          : 'Loan',
      sanctionedAmount: (json['sanctioned_amount'] as num?)?.toDouble() ?? 0.0,
      sanctionDate: json['sanction_date'] != null
          ? DateTime.tryParse(json['sanction_date'].toString())
          : null,
      totalRecovery: (json['total_recovery'] as num?)?.toDouble() ?? 0.0,
      firmName: json['firm_name']?.toString(),
      submissionAtBank: json['submission_at_bank']?.toString(),
      emailId: json['email_id']?.toString(),
      statementStatus: json['statement_status']?.toString(),
      disbursedAmount: (json['disbursed_amount'] as num?)?.toDouble() ?? 0.0,
      interestRate: (json['interest_rate'] as num?)?.toDouble() ?? 0.0,
      rateType: json['rate_type']?.toString() ?? 'Fixed',
      tenureMonths: (json['tenure_months'] as num?)?.toInt() ?? 0,
      emiAmount: (json['emi_amount'] as num?)?.toDouble() ?? 0.0,
      disbursalDate: json['disbursal_date'] != null
          ? DateTime.tryParse(json['disbursal_date'].toString())
          : null,
      emiStartDate: json['emi_start_date'] != null
          ? DateTime.tryParse(json['emi_start_date'].toString())
          : null,
      dueDay: (json['due_day'] as num?)?.toInt(),
      maturityDate: json['maturity_date'] != null
          ? DateTime.tryParse(json['maturity_date'].toString())
          : null,
      status: json['status']?.toString() ?? 'Active',
      notes: json['notes']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      transactions: transactions,
    );
  }

  Map<String, dynamic> toJson() => {
        'company_id': companyId,
        'account_name': accountName,
        'lender_name': lenderName,
        'branch': branch,
        'loan_account_number': loanAccountNumber,
        'loan_type': loanType,
        'ac_type': acType,
        'sanctioned_amount': sanctionedAmount,
        'sanction_date': sanctionDate?.toIso8601String().split('T').first,
        'total_recovery': totalRecovery,
        'firm_name': firmName,
        'submission_at_bank': submissionAtBank,
        'email_id': emailId,
        'statement_status': statementStatus,
        'disbursed_amount': disbursedAmount,
        'interest_rate': interestRate,
        'rate_type': rateType,
        'tenure_months': tenureMonths,
        'emi_amount': emiAmount,
        'disbursal_date': disbursalDate?.toIso8601String().split('T').first,
        'emi_start_date': emiStartDate?.toIso8601String().split('T').first,
        'due_day': dueDay,
        'maturity_date': maturityDate?.toIso8601String().split('T').first,
        'status': status,
        'notes': notes,
      };
}
