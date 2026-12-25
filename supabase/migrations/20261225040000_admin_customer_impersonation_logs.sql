-- ==============================================================================
-- Migration: Audit log for Admin/Super Admin "View as Customer" sessions
-- Tracks which admin inspected or acted inside which customer portal view.
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.admin_customer_impersonation_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  admin_name TEXT,
  admin_role TEXT NOT NULL,
  customer_id UUID NOT NULL REFERENCES public.customers(id) ON DELETE CASCADE,
  customer_name TEXT,
  access_mode TEXT NOT NULL CHECK (access_mode IN ('read_only', 'full_access')),
  started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ended_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_admin_cust_imp_logs_admin
  ON public.admin_customer_impersonation_logs(admin_id, started_at DESC);

CREATE INDEX IF NOT EXISTS idx_admin_cust_imp_logs_customer
  ON public.admin_customer_impersonation_logs(customer_id, started_at DESC);

ALTER TABLE public.admin_customer_impersonation_logs ENABLE ROW LEVEL SECURITY;

-- Only Admins and Super Admins can insert their own audit log entry
CREATE POLICY "admin_imp_logs_insert"
  ON public.admin_customer_impersonation_logs
  FOR INSERT TO authenticated
  WITH CHECK (
    admin_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND (
          p.role IN ('admin', 'super_admin')
          OR p.roles @> ARRAY['admin']::text[]
          OR p.roles @> ARRAY['super_admin']::text[]
        )
    )
  );

-- Only Admins and Super Admins can update end timestamp on their own log
CREATE POLICY "admin_imp_logs_update_own"
  ON public.admin_customer_impersonation_logs
  FOR UPDATE TO authenticated
  USING (admin_id = auth.uid())
  WITH CHECK (admin_id = auth.uid());

-- Admins see their own logs; Super Admins see all logs
CREATE POLICY "admin_imp_logs_select"
  ON public.admin_customer_impersonation_logs
  FOR SELECT TO authenticated
  USING (
    admin_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND (
          p.role = 'super_admin'
          OR p.roles @> ARRAY['super_admin']::text[]
        )
    )
  );
