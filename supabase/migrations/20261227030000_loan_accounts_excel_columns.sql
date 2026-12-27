-- ============================================================
-- IZYHEAT Loan Accounts — Excel Columns Alignment Migration
-- Adds columns matching the bank loan register Excel sheet:
--   A/C Type, Sanction Date, Total Recovery, Firm,
--   Submission at bank, Email ID, Statement status
-- ============================================================
begin;

alter table public.pm_loan_accounts
  add column if not exists ac_type            text not null default 'Loan',
  add column if not exists sanction_date      date,
  add column if not exists total_recovery     numeric(15,2) not null default 0,
  add column if not exists firm_name          text,
  add column if not exists submission_at_bank text,
  add column if not exists email_id           text,
  add column if not exists statement_status   text;

create index if not exists idx_pm_loan_accounts_acno
  on public.pm_loan_accounts (company_id, loan_account_number);

commit;
