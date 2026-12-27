-- ============================================================
-- IZYHEAT Factory Staff — Technical Checklists Access (RLS)
-- Allows factory role users to read customer project metadata
-- and view/edit the exact same pm_swh_checklist table used
-- inside Finance (100% live sync), without granting access to
-- financial ledgers, expenses, payment terms, or call records.
-- ============================================================
begin;

drop policy if exists pm_projects_factory_read on public.pm_projects;
create policy pm_projects_factory_read on public.pm_projects
  for select to authenticated
  using (
    public.has_role_access(array['factory'])
  );

drop policy if exists pm_swh_checklist_factory_all on public.pm_swh_checklist;
create policy pm_swh_checklist_factory_all on public.pm_swh_checklist
  for all to authenticated
  using (
    public.has_role_access(array['factory'])
  )
  with check (
    public.has_role_access(array['factory'])
  );

commit;
