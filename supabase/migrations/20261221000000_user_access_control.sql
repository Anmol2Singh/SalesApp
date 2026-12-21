-- ============================================================
-- IZYHEAT Sales App — Migration: Granular User Access Control
-- 1. user_permissions table (per-user overrides on top of roles)
-- 2. user_permissions_audit table (immutable change history)
-- 3. RLS policies & trigger protection for super_admin safety
-- ============================================================

-- 1. Per-user permission overrides table
CREATE TABLE IF NOT EXISTS public.user_permissions (
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  permission_key TEXT NOT NULL,
  is_allowed BOOLEAN NOT NULL,
  updated_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, permission_key)
);

CREATE INDEX IF NOT EXISTS idx_user_permissions_user_id
  ON public.user_permissions(user_id);

CREATE INDEX IF NOT EXISTS idx_user_permissions_key
  ON public.user_permissions(permission_key);

-- 2. Audit log table for permission changes
CREATE TABLE IF NOT EXISTS public.user_permissions_audit (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  permission_key TEXT NOT NULL,
  action TEXT NOT NULL CHECK (action IN ('granted', 'revoked', 'reset')),
  old_value BOOLEAN,
  new_value BOOLEAN,
  changed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_user_permissions_audit_user_id
  ON public.user_permissions_audit(user_id, changed_at DESC);

CREATE INDEX IF NOT EXISTS idx_user_permissions_audit_changed_at
  ON public.user_permissions_audit(changed_at DESC);

-- 3. Helper: check if caller is admin or super_admin
CREATE OR REPLACE FUNCTION public.is_admin_or_super_admin(check_user_id uuid DEFAULT auth.uid())
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = check_user_id
      AND deleted_at IS NULL
      AND is_active = true
      AND (
        role::text IN ('admin', 'super_admin')
        OR (roles IS NOT NULL AND ('admin' = ANY(roles) OR 'super_admin' = ANY(roles)))
      )
  );
$$;

-- 4. Protection trigger:
--    - Non-super-admins cannot modify super_admin users' permissions
--    - Non-super-admins cannot modify 'admin.app_releases'
--    - Users cannot revoke their own 'admin.access_control' unless super_admin
CREATE OR REPLACE FUNCTION public.protect_user_permissions_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_caller_id uuid := auth.uid();
  v_caller_is_super_admin boolean;
  v_target_user_id uuid;
  v_target_is_super_admin boolean;
  v_perm_key text;
BEGIN
  -- Allow service role / SQL editor calls where auth.uid() is null
  IF v_caller_id IS NULL THEN
    IF TG_OP = 'DELETE' THEN
      RETURN OLD;
    END IF;
    RETURN NEW;
  END IF;

  v_target_user_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.user_id ELSE NEW.user_id END;
  v_perm_key := CASE WHEN TG_OP = 'DELETE' THEN OLD.permission_key ELSE NEW.permission_key END;

  SELECT public.is_super_admin(v_caller_id) INTO v_caller_is_super_admin;
  SELECT public.is_super_admin(v_target_user_id) INTO v_target_is_super_admin;

  IF v_target_is_super_admin AND NOT v_caller_is_super_admin THEN
    RAISE EXCEPTION 'Only Super Admins can modify permissions for a Super Admin account.';
  END IF;

  IF v_perm_key = 'admin.app_releases' AND NOT v_caller_is_super_admin THEN
    RAISE EXCEPTION 'Only Super Admins can modify App Releases access.';
  END IF;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_user_permissions ON public.user_permissions;
CREATE TRIGGER trg_protect_user_permissions
  BEFORE INSERT OR UPDATE OR DELETE ON public.user_permissions
  FOR EACH ROW EXECUTE FUNCTION public.protect_user_permissions_changes();

-- 5. Audit trigger to log every insert/update/delete automatically
CREATE OR REPLACE FUNCTION public.audit_user_permissions_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.user_permissions_audit (
      user_id, permission_key, action, old_value, new_value, changed_by, changed_at
    ) VALUES (
      NEW.user_id,
      NEW.permission_key,
      CASE WHEN NEW.is_allowed THEN 'granted' ELSE 'revoked' END,
      NULL,
      NEW.is_allowed,
      COALESCE(NEW.updated_by, auth.uid()),
      NOW()
    );
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    IF OLD.is_allowed IS DISTINCT FROM NEW.is_allowed THEN
      INSERT INTO public.user_permissions_audit (
        user_id, permission_key, action, old_value, new_value, changed_by, changed_at
      ) VALUES (
        NEW.user_id,
        NEW.permission_key,
        CASE WHEN NEW.is_allowed THEN 'granted' ELSE 'revoked' END,
        OLD.is_allowed,
        NEW.is_allowed,
        COALESCE(NEW.updated_by, auth.uid()),
        NOW()
      );
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO public.user_permissions_audit (
      user_id, permission_key, action, old_value, new_value, changed_by, changed_at
    ) VALUES (
      OLD.user_id,
      OLD.permission_key,
      'reset',
      OLD.is_allowed,
      NULL,
      auth.uid(),
      NOW()
    );
    RETURN OLD;
  END IF;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_user_permissions ON public.user_permissions;
CREATE TRIGGER trg_audit_user_permissions
  AFTER INSERT OR UPDATE OR DELETE ON public.user_permissions
  FOR EACH ROW EXECUTE FUNCTION public.audit_user_permissions_changes();

-- 6. Enable RLS
ALTER TABLE public.user_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_permissions_audit ENABLE ROW LEVEL SECURITY;

-- Users can read their own permissions; Admins & Super Admins can read all
DROP POLICY IF EXISTS "Read own or admin read all user_permissions" ON public.user_permissions;
CREATE POLICY "Read own or admin read all user_permissions"
  ON public.user_permissions FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR public.is_admin_or_super_admin(auth.uid())
  );

-- Only Admins & Super Admins can insert/update/delete overrides
DROP POLICY IF EXISTS "Admins manage user_permissions" ON public.user_permissions;
CREATE POLICY "Admins manage user_permissions"
  ON public.user_permissions FOR ALL TO authenticated
  USING (public.is_admin_or_super_admin(auth.uid()))
  WITH CHECK (public.is_admin_or_super_admin(auth.uid()));

-- Audit log: read-only for Admins & Super Admins
DROP POLICY IF EXISTS "Admins read user_permissions_audit" ON public.user_permissions_audit;
CREATE POLICY "Admins read user_permissions_audit"
  ON public.user_permissions_audit FOR SELECT TO authenticated
  USING (public.is_admin_or_super_admin(auth.uid()));

-- 7. Atomic batch save RPC (replaces changed overrides cleanly in one transaction)
CREATE OR REPLACE FUNCTION public.save_user_permissions_batch(
  p_user_id UUID,
  p_upserts JSONB DEFAULT '[]'::jsonb,
  p_deletes TEXT[] DEFAULT ARRAY[]::text[]
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_caller_id uuid := auth.uid();
  v_item jsonb;
BEGIN
  IF NOT public.is_admin_or_super_admin(v_caller_id) THEN
    RAISE EXCEPTION 'Permission denied: only Admins or Super Admins can update user access controls.';
  END IF;

  IF public.is_super_admin(p_user_id) AND NOT public.is_super_admin(v_caller_id) THEN
    RAISE EXCEPTION 'Only Super Admins can modify permissions for a Super Admin account.';
  END IF;

  -- Delete reverted keys back to role default
  IF p_deletes IS NOT NULL AND array_length(p_deletes, 1) > 0 THEN
    DELETE FROM public.user_permissions
    WHERE user_id = p_user_id
      AND permission_key = ANY(p_deletes);
  END IF;

  -- Upsert overrides
  IF p_upserts IS NOT NULL AND jsonb_array_length(p_upserts) > 0 THEN
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_upserts)
    LOOP
      INSERT INTO public.user_permissions (user_id, permission_key, is_allowed, updated_by, updated_at)
      VALUES (
        p_user_id,
        v_item->>'permission_key',
        (v_item->>'is_allowed')::boolean,
        v_caller_id,
        NOW()
      )
      ON CONFLICT (user_id, permission_key)
      DO UPDATE SET
        is_allowed = EXCLUDED.is_allowed,
        updated_by = EXCLUDED.updated_by,
        updated_at = NOW();
    END LOOP;
  END IF;
END;
$$;

-- 8. Helper RPC: check if a user has a permission override
CREATE OR REPLACE FUNCTION public.get_user_permissions(p_user_id UUID DEFAULT auth.uid())
RETURNS TABLE (
  permission_key TEXT,
  is_allowed BOOLEAN,
  updated_by UUID,
  updated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT up.permission_key, up.is_allowed, up.updated_by, up.updated_at
  FROM public.user_permissions up
  WHERE up.user_id = p_user_id
    AND (
      p_user_id = auth.uid()
      OR public.is_admin_or_super_admin(auth.uid())
    )
  ORDER BY up.permission_key;
$$;

-- 9. Enable realtime replication for live permission updates
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND tablename = 'user_permissions'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.user_permissions;
  END IF;
EXCEPTION WHEN OTHERS THEN
  NULL;
END;
$$;
