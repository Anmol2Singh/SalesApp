-- ============================================================
-- IZYHEAT Sales App — Migration: Allow Multiple Purchase Orders per Deal
-- Drops the UNIQUE constraint on purchase_orders(pipeline_id) so a deal
-- can have multiple POs assigned to different vendors.
-- ============================================================

DO $$
DECLARE
  v_constraint text;
BEGIN
  SELECT conname INTO v_constraint
  FROM pg_constraint
  WHERE conrelid = 'public.purchase_orders'::regclass
    AND contype = 'u'
    AND pg_get_constraintdef(oid) ILIKE '%(pipeline_id)%';

  IF v_constraint IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.purchase_orders DROP CONSTRAINT %I', v_constraint);
  END IF;
END;
$$;

CREATE INDEX IF NOT EXISTS idx_purchase_orders_pipeline_id
  ON public.purchase_orders(pipeline_id);
