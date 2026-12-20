-- 056_qg_is_admin_include_super_admin.sql
-- Fix: qg_is_admin() excluded super_admin, causing RLS to reject upserts to qg_settings
-- (including delivery_challan_vehicles and delivery_challan_persons).

CREATE OR REPLACE FUNCTION public.qg_is_admin()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid()
      AND deleted_at IS NULL
      AND (
        role::text IN ('admin', 'super_admin')
        OR (
          roles IS NOT NULL
          AND (
            'admin' = ANY(roles::text[])
            OR 'super_admin' = ANY(roles::text[])
          )
        )
      )
  );
$$;
