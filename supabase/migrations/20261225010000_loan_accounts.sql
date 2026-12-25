-- ============================================================
-- IZYHEAT Sales App — Migration: Loan Accounts & Repayments Ledger
-- 1. pm_loan_accounts (loan profile & master metadata)
-- 2. pm_loan_transactions (EMI, principal/interest/charges debits & disbursals)
-- 3. RLS policies & indexes
-- ============================================================

CREATE TABLE IF NOT EXISTS public.pm_loan_accounts (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id          TEXT NOT NULL DEFAULT 'insiya-solar',
  account_name        TEXT NOT NULL,
  lender_name         TEXT NOT NULL,
  branch              TEXT,
  loan_account_number TEXT,
  loan_type           TEXT NOT NULL DEFAULT 'Term Loan',
  sanctioned_amount   NUMERIC(15,2) NOT NULL DEFAULT 0,
  disbursed_amount    NUMERIC(15,2) NOT NULL DEFAULT 0,
  interest_rate       NUMERIC(6,3) NOT NULL DEFAULT 0,
  rate_type           TEXT NOT NULL DEFAULT 'Fixed',
  tenure_months       INTEGER NOT NULL DEFAULT 0,
  emi_amount          NUMERIC(15,2) NOT NULL DEFAULT 0,
  disbursal_date      DATE,
  emi_start_date      DATE,
  due_day             INTEGER,
  maturity_date       DATE,
  status              TEXT NOT NULL DEFAULT 'Active' CHECK (status IN ('Active', 'Closed', 'Foreclosed')),
  notes               TEXT,
  created_by          UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_pm_loan_accounts_company_id
  ON public.pm_loan_accounts(company_id);

CREATE INDEX IF NOT EXISTS idx_pm_loan_accounts_status
  ON public.pm_loan_accounts(status);

CREATE TABLE IF NOT EXISTS public.pm_loan_transactions (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loan_account_id   UUID NOT NULL REFERENCES public.pm_loan_accounts(id) ON DELETE CASCADE,
  date              DATE NOT NULL DEFAULT CURRENT_DATE,
  entry_type        TEXT NOT NULL DEFAULT 'EMI Payment',
  emi_number        INTEGER,
  total_amount      NUMERIC(15,2) NOT NULL DEFAULT 0,
  principal_amount  NUMERIC(15,2) NOT NULL DEFAULT 0,
  interest_amount   NUMERIC(15,2) NOT NULL DEFAULT 0,
  other_charges     NUMERIC(15,2) NOT NULL DEFAULT 0,
  payment_mode      TEXT NOT NULL DEFAULT 'Auto-Debit / NACH',
  paid_from_account TEXT,
  reference_no      TEXT,
  particulars       TEXT,
  created_by        UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_pm_loan_transactions_account_date
  ON public.pm_loan_transactions(loan_account_id, date ASC, created_at ASC);

ALTER TABLE public.pm_loan_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pm_loan_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Finance roles manage pm_loan_accounts" ON public.pm_loan_accounts;
CREATE POLICY "Finance roles manage pm_loan_accounts"
  ON public.pm_loan_accounts FOR ALL TO authenticated
  USING (
    public.has_role_access(ARRAY['admin', 'super_admin', 'manager', 'accounts'])
  )
  WITH CHECK (
    public.has_role_access(ARRAY['admin', 'super_admin', 'manager', 'accounts'])
  );

DROP POLICY IF EXISTS "Finance roles manage pm_loan_transactions" ON public.pm_loan_transactions;
CREATE POLICY "Finance roles manage pm_loan_transactions"
  ON public.pm_loan_transactions FOR ALL TO authenticated
  USING (
    public.has_role_access(ARRAY['admin', 'super_admin', 'manager', 'accounts'])
  )
  WITH CHECK (
    public.has_role_access(ARRAY['admin', 'super_admin', 'manager', 'accounts'])
  );
