-- ============================================================
-- ONE-TIME DATA FIX: Convert historical naive-IST timestamps
-- stored as UTC (+00) in CRM tables back to true UTC.
--
-- Background:
--   Before 2026-12-31, crm_providers.dart wrote
--   DateTime.now().toIso8601String() (IST clock without 'Z'),
--   so PostgreSQL stored e.g. 7:55 PM IST as 19:55:00+00 UTC.
--   Subtracting 5h 30m converts them to real UTC (14:25:00+00),
--   which then displays accurately as 7:55 PM IST in the app & PDF.
--
-- IMPORTANT: Run this script ONCE in Supabase SQL Editor.
-- Do NOT re-run it on rows created after the Dart fix is deployed.
-- ============================================================
begin;

update public.crm_prospects
set created_at = created_at - interval '5 hours 30 minutes',
    updated_at = updated_at - interval '5 hours 30 minutes'
where created_at < '2026-12-31T17:35:00Z';

update public.crm_leads
set created_at = created_at - interval '5 hours 30 minutes',
    updated_at = updated_at - interval '5 hours 30 minutes'
where created_at < '2026-12-31T17:35:00Z';

update public.crm_communications
set created_at = created_at - interval '5 hours 30 minutes'
where created_at < '2026-12-31T17:35:00Z';

commit;
