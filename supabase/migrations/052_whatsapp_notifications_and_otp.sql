-- ==============================================================================
-- Migration 052: WhatsApp Quotation Approval Notifications & WhatsApp OTP
-- Modules B & C
-- ==============================================================================

-- 1. Private Storage Bucket for Quotation PDFs
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'quotation-pdfs',
  'quotation-pdfs',
  false,
  20971520, -- 20 MB per PDF
  ARRAY['application/pdf']
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Staff can upload quotation PDFs" ON storage.objects;
CREATE POLICY "Staff can upload quotation PDFs"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'quotation-pdfs');

DROP POLICY IF EXISTS "Staff can update quotation PDFs" ON storage.objects;
CREATE POLICY "Staff can update quotation PDFs"
  ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'quotation-pdfs');

DROP POLICY IF EXISTS "Admins can read quotation PDFs" ON storage.objects;
CREATE POLICY "Admins can read quotation PDFs"
  ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'quotation-pdfs'
    AND EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.is_active = true
        AND (
          p.role::text IN ('admin', 'super_admin', 'sales_head', 'sales')
          OR 'admin' = ANY(p.roles::text[])
          OR 'super_admin' = ANY(p.roles::text[])
        )
    )
  );

-- 2. Admin Notification Preferences & WhatsApp Consent
CREATE TABLE IF NOT EXISTS public.notification_preferences (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  whatsapp_phone text,
  whatsapp_quotation_consent boolean NOT NULL DEFAULT false,
  updated_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.notification_preferences ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users and admins can read notification_preferences" ON public.notification_preferences;
CREATE POLICY "Users and admins can read notification_preferences"
  ON public.notification_preferences FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.is_active = true
        AND (
          p.role::text IN ('admin', 'super_admin')
          OR 'admin' = ANY(p.roles::text[])
          OR 'super_admin' = ANY(p.roles::text[])
        )
    )
  );

DROP POLICY IF EXISTS "Users and admins can upsert notification_preferences" ON public.notification_preferences;
CREATE POLICY "Users and admins can upsert notification_preferences"
  ON public.notification_preferences FOR ALL TO authenticated
  USING (
    user_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.is_active = true
        AND (
          p.role::text IN ('admin', 'super_admin')
          OR 'admin' = ANY(p.roles::text[])
          OR 'super_admin' = ANY(p.roles::text[])
        )
    )
  )
  WITH CHECK (
    user_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.is_active = true
        AND (
          p.role::text IN ('admin', 'super_admin')
          OR 'admin' = ANY(p.roles::text[])
          OR 'super_admin' = ANY(p.roles::text[])
        )
    )
  );

-- 3. Immutable Quotation PDF Revisions
CREATE TABLE IF NOT EXISTS public.quotation_pdf_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  quotation_id uuid NOT NULL REFERENCES public.quotations(id) ON DELETE CASCADE,
  pipeline_id uuid REFERENCES public.sales_pipelines(id) ON DELETE SET NULL,
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  storage_path text NOT NULL,
  sha256 text,
  file_size_bytes bigint,
  meta_media_id text,
  meta_media_uploaded_at timestamptz,
  created_by uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (quotation_id, revision)
);

CREATE INDEX IF NOT EXISTS idx_quotation_pdf_versions_qt
  ON public.quotation_pdf_versions(quotation_id, revision DESC);

ALTER TABLE public.quotation_pdf_versions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated staff can manage quotation_pdf_versions" ON public.quotation_pdf_versions;
CREATE POLICY "Authenticated staff can manage quotation_pdf_versions"
  ON public.quotation_pdf_versions FOR ALL TO authenticated
  USING (true)
  WITH CHECK (true);

-- 4. Durable Notification Outbox (Per-Recipient Jobs with Idempotency)
CREATE TABLE IF NOT EXISTS public.notification_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_type text NOT NULL DEFAULT 'quotation_approval_required',
  quotation_id uuid REFERENCES public.quotations(id) ON DELETE CASCADE,
  pipeline_id uuid REFERENCES public.sales_pipelines(id) ON DELETE SET NULL,
  revision integer NOT NULL DEFAULT 1,
  recipient_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  recipient_phone text NOT NULL,
  idempotency_key text NOT NULL UNIQUE,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'queued'
    CHECK (status IN ('queued', 'processing', 'sent', 'failed', 'dead_letter', 'cancelled')),
  attempt_count integer NOT NULL DEFAULT 0,
  max_attempts integer NOT NULL DEFAULT 5,
  next_retry_at timestamptz NOT NULL DEFAULT now(),
  locked_at timestamptz,
  last_error text,
  is_permanent_error boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notification_outbox_pending
  ON public.notification_outbox(status, next_retry_at)
  WHERE status IN ('queued', 'failed');

ALTER TABLE public.notification_outbox ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can read notification_outbox" ON public.notification_outbox;
CREATE POLICY "Admins can read notification_outbox"
  ON public.notification_outbox FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.is_active = true
        AND (
          p.role::text IN ('admin', 'super_admin')
          OR 'admin' = ANY(p.roles::text[])
          OR 'super_admin' = ANY(p.roles::text[])
        )
    )
  );

-- 5. WhatsApp Message Delivery Logs (OTP values are strictly excluded)
CREATE TABLE IF NOT EXISTS public.whatsapp_message_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  outbox_id uuid REFERENCES public.notification_outbox(id) ON DELETE SET NULL,
  quotation_id uuid REFERENCES public.quotations(id) ON DELETE SET NULL,
  quotation_number text,
  pipeline_id uuid REFERENCES public.sales_pipelines(id) ON DELETE SET NULL,
  recipient_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  recipient_name text,
  masked_phone text NOT NULL,
  template_name text NOT NULL,
  message_category text NOT NULL DEFAULT 'UTILITY',
  provider_message_id text UNIQUE,
  delivery_status text NOT NULL DEFAULT 'queued'
    CHECK (delivery_status IN ('queued', 'processing', 'sent', 'delivered', 'read', 'failed')),
  attempt_count integer NOT NULL DEFAULT 1,
  error_code text,
  error_message text,
  sent_at timestamptz,
  delivered_at timestamptz,
  read_at timestamptz,
  failed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_whatsapp_logs_created_at
  ON public.whatsapp_message_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_whatsapp_logs_quotation_no
  ON public.whatsapp_message_logs(quotation_number);
CREATE INDEX IF NOT EXISTS idx_whatsapp_logs_status
  ON public.whatsapp_message_logs(delivery_status);

ALTER TABLE public.whatsapp_message_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins can read whatsapp_message_logs" ON public.whatsapp_message_logs;
CREATE POLICY "Admins can read whatsapp_message_logs"
  ON public.whatsapp_message_logs FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.is_active = true
        AND (
          p.role::text IN ('admin', 'super_admin')
          OR 'admin' = ANY(p.roles::text[])
          OR 'super_admin' = ANY(p.roles::text[])
        )
    )
  );

-- 6. Server-side Customer OTP Challenge & Rate-Limit Table (Hashed OTP only, never plaintext)
CREATE TABLE IF NOT EXISTS public.customer_otp_challenges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone_e164 text NOT NULL,
  channel text NOT NULL CHECK (channel IN ('whatsapp', 'sms')),
  otp_hash text NOT NULL,
  otp_salt text NOT NULL,
  attempts integer NOT NULL DEFAULT 0,
  max_attempts integer NOT NULL DEFAULT 5,
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_customer_otp_phone_created
  ON public.customer_otp_challenges(phone_e164, created_at DESC);

ALTER TABLE public.customer_otp_challenges ENABLE ROW LEVEL SECURITY;
-- Denied to all client roles; accessed exclusively via service_role in Edge Functions.

-- 7. Backend Trigger: Enqueue WhatsApp Quotation Approval Jobs on pending_approval transition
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
      np.whatsapp_phone
    FROM public.profiles p
    INNER JOIN public.notification_preferences np
      ON np.user_id = p.id
    WHERE p.is_active = true
      AND np.whatsapp_quotation_consent = true
      AND np.whatsapp_phone IS NOT NULL
      AND trim(np.whatsapp_phone) <> ''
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
      trim(v_admin.whatsapp_phone),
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

DROP TRIGGER IF EXISTS trg_enqueue_quotation_approval_whatsapp ON public.quotations;
CREATE TRIGGER trg_enqueue_quotation_approval_whatsapp
  AFTER INSERT OR UPDATE OF status ON public.quotations
  FOR EACH ROW
  EXECUTE FUNCTION public.enqueue_quotation_approval_whatsapp();
