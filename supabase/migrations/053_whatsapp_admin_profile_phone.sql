-- 053_whatsapp_admin_profile_phone.sql
-- Use Admin Panel phone number (profiles.phone) as the default WhatsApp number
-- for active admins/super_admins, with optional override/opt-out in notification_preferences.

CREATE OR REPLACE FUNCTION public.enqueue_quotation_approval_whatsapp()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rev integer;
  v_submitter text;
  v_customer text;
  v_admin record;
  v_idem text;
BEGIN
  IF NEW.status::text <> 'pending_approval' THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND OLD.status::text = 'pending_approval' THEN
    RETURN NEW;
  END IF;

  SELECT COALESCE(MAX(revision), 0) + 1
  INTO v_rev
  FROM public.quotation_pdf_versions
  WHERE quotation_id = NEW.id;

  SELECT COALESCE(full_name, 'Sales Team')
  INTO v_submitter
  FROM public.profiles
  WHERE id = auth.uid();

  v_customer := COALESCE(NULLIF(trim(NEW.customer_name), ''), 'Valued Customer');

  FOR v_admin IN
    SELECT
      p.id AS user_id,
      COALESCE(p.full_name, 'Administrator') AS full_name,
      COALESCE(NULLIF(trim(np.whatsapp_phone), ''), NULLIF(trim(p.phone), '')) AS target_phone
    FROM public.profiles p
    LEFT JOIN public.notification_preferences np
      ON np.user_id = p.id
    WHERE p.is_active = true
      AND COALESCE(np.whatsapp_quotation_consent, true) = true
      AND COALESCE(NULLIF(trim(np.whatsapp_phone), ''), NULLIF(trim(p.phone), '')) IS NOT NULL
      AND (
        p.role::text IN ('admin', 'super_admin')
        OR 'admin' = ANY(p.roles::text[])
        OR 'super_admin' = ANY(p.roles::text[])
      )
  LOOP
    v_idem := 'qt_approval:' || NEW.id::text || ':rev' || v_rev::text || ':' || v_admin.user_id::text;

    INSERT INTO public.notification_outbox (
      event_type,
      quotation_id,
      pipeline_id,
      revision,
      recipient_user_id,
      recipient_phone,
      idempotency_key,
      payload,
      status
    )
    VALUES (
      'quotation_approval_required',
      NEW.id,
      NEW.pipeline_id,
      v_rev,
      v_admin.user_id,
      trim(v_admin.target_phone),
      v_idem,
      jsonb_build_object(
        'quotation_number', NEW.quotation_number,
        'customer_name', v_customer,
        'order_date', COALESCE(NEW.order_date, NEW.created_at),
        'submitted_by', COALESCE(NULLIF(trim(NEW.salesman), ''), v_submitter, 'Sales Executive'),
        'grand_total', COALESCE(NEW.grand_total, 0),
        'recipient_name', v_admin.full_name
      ),
      'queued'
    )
    ON CONFLICT (idempotency_key) DO NOTHING;
  END LOOP;

  RETURN NEW;
END;
$$;
