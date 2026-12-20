-- 055_fix_store_items_status.sql
-- Fix: Saving Store Items must NOT automatically mark Factory Order as in_production/completed
-- or bump sales_pipelines.current_step to purchase_order.

CREATE OR REPLACE FUNCTION public.save_factory_store_balance(
  p_pipeline_id uuid,
  p_store_items jsonb,
  p_expected_store_updated_at timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  active_pipeline public.sales_pipelines;
  factory public.factory_orders;
  purchase public.purchase_orders;
  shortages jsonb;
  caller_role text := public.get_my_role()::text;
BEGIN
  IF caller_role IS NULL OR caller_role NOT IN ('admin', 'super_admin', 'factory') THEN
    RAISE EXCEPTION 'Only factory staff and administrators can save Store availability';
  END IF;

  SELECT * INTO STRICT active_pipeline FROM public.sales_pipelines
    WHERE id = p_pipeline_id AND deleted_at IS NULL
    FOR UPDATE;
  IF active_pipeline.current_step::text NOT IN ('boq', 'factory_order', 'purchase_order', 'completed') THEN
    RAISE EXCEPTION 'The deal has not reached BOQ / Factory Order';
  END IF;

  SELECT * INTO factory FROM public.factory_orders WHERE pipeline_id = p_pipeline_id;
  IF factory.updated_at IS DISTINCT FROM p_expected_store_updated_at THEN
    RAISE EXCEPTION 'Factory Order changed. Reopen Store availability and try again';
  END IF;
  SELECT * INTO purchase FROM public.purchase_orders WHERE pipeline_id = p_pipeline_id FOR UPDATE;
  IF factory.deleted_at IS NOT NULL OR purchase.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'Restore the archived order before saving Store availability';
  END IF;

  IF factory.store_balance_confirmed
      AND (purchase.status::text IN ('ordered', 'received')
           OR coalesce(active_pipeline.notes, '') ~ '"source"[[:space:]]*:[[:space:]]*"store_purchase"') THEN
    IF factory.store_items IS DISTINCT FROM p_store_items THEN
      RAISE EXCEPTION 'Store quantities are locked after a purchase PDF or delivery challan is issued';
    END IF;
    RETURN to_jsonb(factory);
  END IF;

  IF jsonb_typeof(p_store_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_store_items) = 0 THEN
    RAISE EXCEPTION 'Store availability requires at least one material';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_store_items) AS line
    WHERE coalesce(btrim(line->>'item_name'), '') = ''
       OR coalesce((line->>'required_qty')::numeric, 0) <= 0
       OR coalesce((line->>'avail_qty')::numeric, -1) < 0
       OR (line->>'avail_qty')::numeric > (line->>'required_qty')::numeric
       OR (line->>'is_available')::boolean IS NULL
       OR (NOT (line->>'is_available')::boolean AND (line->>'avail_qty')::numeric <> 0)
  ) THEN
    RAISE EXCEPTION 'Invalid Store quantity';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'description', line->>'item_name',
    'unit', line->>'unit',
    'qty', (line->>'required_qty')::numeric - (line->>'avail_qty')::numeric,
    'purchased_qty', 0,
    'unit_price', 0,
    'total', 0
  ) ORDER BY item_position), '[]'::jsonb)
  INTO shortages
  FROM jsonb_array_elements(p_store_items) WITH ORDINALITY AS entries(line, item_position)
  WHERE (line->>'required_qty')::numeric > (line->>'avail_qty')::numeric;

  -- Insert as 'pending' so Factory Order is NOT falsely marked Ready / Completed.
  INSERT INTO public.factory_orders (pipeline_id, status, store_items, store_balance_confirmed)
  VALUES (p_pipeline_id, 'pending', p_store_items, true)
  ON CONFLICT (pipeline_id) DO UPDATE
    SET store_items = EXCLUDED.store_items, store_balance_confirmed = true
  RETURNING * INTO factory;

  IF purchase.id IS NOT NULL THEN
    UPDATE public.purchase_orders
      SET items = shortages, status = 'pending', pdf_url = NULL
      WHERE id = purchase.id;
  ELSIF jsonb_array_length(shortages) > 0 THEN
    INSERT INTO public.purchase_orders (pipeline_id, items, status)
      VALUES (p_pipeline_id, shortages, 'pending');
  END IF;

  -- Do NOT auto-advance current_step to 'purchase_order' or mark Factory Order completed.
  UPDATE public.sales_pipelines
     SET status = CASE WHEN status = 'completed' THEN 'in_progress'::public.pipeline_status ELSE status END
   WHERE id = p_pipeline_id;

  RETURN to_jsonb(factory);
END;
$$;
