ALTER TABLE public.customers
  ADD COLUMN IF NOT EXISTS parent_customer_id uuid REFERENCES public.customers(id) ON DELETE RESTRICT;

CREATE INDEX customers_parent_customer_id_idx
  ON public.customers(parent_customer_id) WHERE parent_customer_id IS NOT NULL;

CREATE UNIQUE INDEX customers_active_firm_name_idx
  ON public.customers(parent_customer_id, lower(btrim(customer_name)))
  WHERE parent_customer_id IS NOT NULL AND deleted_at IS NULL;

CREATE OR REPLACE FUNCTION public.enforce_customer_firm_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  base public.customers;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.parent_customer_id IS DISTINCT FROM NEW.parent_customer_id THEN
    RAISE EXCEPTION 'The base customer of a firm profile cannot be changed';
  END IF;

  IF NEW.parent_customer_id IS NULL THEN
    IF TG_OP = 'UPDATE' AND NEW.customer_name IS DISTINCT FROM OLD.customer_name
       AND EXISTS (
         SELECT 1 FROM public.customers AS profile
         WHERE profile.parent_customer_id = NEW.id AND profile.deleted_at IS NULL
           AND lower(btrim(profile.customer_name)) = lower(btrim(NEW.customer_name))
       ) THEN
      RAISE EXCEPTION 'A profile already uses this firm name';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF public.get_my_role()::text IS DISTINCT FROM 'admin' THEN
      RAISE EXCEPTION 'Only administrators can create firm profiles';
    END IF;
    SELECT * INTO base FROM public.customers
      WHERE id = NEW.parent_customer_id FOR SHARE;
    IF base.deleted_at IS NOT NULL OR nullif(btrim(base.phone), '') IS NULL THEN
      RAISE EXCEPTION 'The base customer must be active and have a mobile number';
    END IF;
  ELSE
    SELECT * INTO base FROM public.customers WHERE id = NEW.parent_customer_id;
  END IF;

  IF base.id IS NULL OR base.parent_customer_id IS NOT NULL THEN
    RAISE EXCEPTION 'Select a base customer';
  END IF;
  NEW.customer_name := nullif(btrim(NEW.customer_name), '');
  IF NEW.customer_name IS NULL OR
      lower(NEW.customer_name) = lower(btrim(coalesce(base.customer_name, base.company_name))) THEN
    RAISE EXCEPTION 'Use a firm name different from the base customer';
  END IF;

  NEW.phone := base.phone;
  NEW.created_by := base.created_by;
  NEW.assigned_to := base.assigned_to;
  RETURN NEW;
END;
$$;

CREATE TRIGGER customers_enforce_firm_profile
  BEFORE INSERT OR UPDATE ON public.customers
  FOR EACH ROW EXECUTE FUNCTION public.enforce_customer_firm_profile();

CREATE OR REPLACE FUNCTION public.sync_customer_firm_profiles()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.customers
  SET phone = NEW.phone,
      created_by = NEW.created_by,
      assigned_to = NEW.assigned_to
  WHERE parent_customer_id = NEW.id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER customers_sync_firm_profiles
  AFTER UPDATE OF phone, created_by, assigned_to ON public.customers
  FOR EACH ROW
  WHEN (NEW.parent_customer_id IS NULL AND (
    OLD.phone IS DISTINCT FROM NEW.phone
    OR OLD.created_by IS DISTINCT FROM NEW.created_by
    OR OLD.assigned_to IS DISTINCT FROM NEW.assigned_to
  ))
  EXECUTE FUNCTION public.sync_customer_firm_profiles();

CREATE OR REPLACE FUNCTION public.check_deal_firm_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.customers AS firm
    JOIN public.customers AS base ON base.id = firm.parent_customer_id
    WHERE firm.id = NEW.customer_id
      AND (firm.deleted_at IS NOT NULL OR base.deleted_at IS NOT NULL)
  ) THEN
    RAISE EXCEPTION 'The firm profile and base customer must be active';
  END IF;
  IF public.get_my_role()::text = 'sales' AND EXISTS (
    SELECT 1 FROM public.customers AS firm
    WHERE firm.id = NEW.customer_id
      AND firm.parent_customer_id IS NOT NULL
      AND firm.created_by IS DISTINCT FROM auth.uid()
      AND firm.assigned_to IS DISTINCT FROM auth.uid()
  ) THEN
    RAISE EXCEPTION 'You do not have access to this firm profile';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER sales_pipelines_check_firm_profile
  BEFORE INSERT OR UPDATE OF customer_id ON public.sales_pipelines
  FOR EACH ROW EXECUTE FUNCTION public.check_deal_firm_profile();

CREATE OR REPLACE FUNCTION public.create_auth_user_for_customer()
RETURNS TRIGGER AS $$
DECLARE
  new_user_id UUID;
  fallback_email TEXT;
  customer_display_name TEXT;
  clean_email TEXT;
BEGIN
  -- Firm profiles share the base customer's account.
  IF NEW.parent_customer_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  -- If phone is empty or null, we cannot create an auth user account
  IF NEW.phone IS NULL OR NEW.phone = '' THEN
    RETURN NEW;
  END IF;

  -- Clean provided email (NULL if empty or whitespace)
  clean_email := NULLIF(TRIM(COALESCE(NEW.email, '')), '');

  -- Check if a user with this phone already exists in auth.users
  SELECT id INTO new_user_id FROM auth.users WHERE phone = NEW.phone LIMIT 1;

  -- If not found by phone, check by email if set
  IF new_user_id IS NULL AND clean_email IS NOT NULL THEN
    SELECT id INTO new_user_id FROM auth.users WHERE email = clean_email LIMIT 1;
  END IF;

  customer_display_name := COALESCE(NEW.customer_name, NEW.contact_person, NEW.company_name, 'New Customer');

  IF clean_email IS NULL THEN
    fallback_email := NEW.phone || '@izyheat-customer.com';
  ELSE
    fallback_email := clean_email;
  END IF;

  -- If no auth.users record exists, create one with auth fallback email
  IF new_user_id IS NULL THEN
    new_user_id := gen_random_uuid();

    INSERT INTO auth.users (
      id,
      instance_id,
      phone,
      phone_confirmed_at,
      email,
      email_confirmed_at,
      raw_app_meta_data,
      raw_user_meta_data,
      created_at,
      updated_at,
      role,
      aud,
      confirmation_token,
      recovery_token,
      email_change_token_new,
      email_change
    ) VALUES (
      new_user_id,
      '00000000-0000-0000-0000-000000000000',
      NEW.phone,
      NOW(),
      fallback_email,
      NOW(),
      '{"provider": "phone", "providers": ["phone"]}',
      jsonb_build_object('full_name', customer_display_name, 'role', 'customer'),
      NOW(),
      NOW(),
      'authenticated',
      'authenticated',
      '',
      '',
      '',
      ''
    );
  END IF;

  -- Ensure customer_profiles stores ONLY real email (clean_email), never synthetic email
  INSERT INTO public.customer_profiles (id, full_name, email, phone, updated_at)
  VALUES (
    new_user_id,
    customer_display_name,
    clean_email,
    NEW.phone,
    NOW()
  )
  ON CONFLICT (id) DO UPDATE
  SET full_name = EXCLUDED.full_name,
      email = EXCLUDED.email,
      phone = COALESCE(customer_profiles.phone, EXCLUDED.phone),
      updated_at = NOW();

  -- Satisfy the created_by constraint on customers table if NULL
  IF NEW.created_by IS NULL THEN
    SELECT id INTO NEW.created_by FROM public.profiles WHERE role = 'admin' AND is_active = true LIMIT 1;
  END IF;

  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

CREATE OR REPLACE FUNCTION public.search_customers(search_term TEXT, requesting_user_id UUID)
RETURNS TABLE (
  id UUID,
  company_name TEXT,
  contact_person TEXT,
  phone TEXT,
  email TEXT,
  similarity_score REAL
) AS $$
BEGIN
  RETURN QUERY
  SELECT
    c.id,
    c.company_name,
    c.contact_person,
    c.phone,
    c.email,
    GREATEST(
      similarity(c.company_name, search_term),
      CASE WHEN c.phone = search_term THEN 1.0 ELSE 0.0 END,
      CASE WHEN c.email = search_term THEN 1.0 ELSE 0.0 END
    ) AS similarity_score
  FROM customers c
  WHERE
    c.deleted_at IS NULL
    AND c.parent_customer_id IS NULL
    AND (
      c.company_name ILIKE '%' || search_term || '%'
      OR similarity(c.company_name, search_term) > 0.2
      OR c.phone = search_term
      OR c.email ILIKE search_term
    )
  ORDER BY similarity_score DESC
  LIMIT 20;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

