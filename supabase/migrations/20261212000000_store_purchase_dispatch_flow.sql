ALTER TABLE public.factory_orders
  ADD COLUMN IF NOT EXISTS store_balance_confirmed boolean NOT NULL DEFAULT false;

CREATE POLICY factory_orders_purchase_store_read ON public.factory_orders
  FOR SELECT TO authenticated
  USING (
    public.get_my_role()::text = 'purchase'
    AND deleted_at IS NULL
    AND EXISTS (
      SELECT 1 FROM public.sales_pipelines AS pipeline
      WHERE pipeline.id = pipeline_id AND pipeline.deleted_at IS NULL
    )
  );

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
  IF caller_role IS NULL OR caller_role NOT IN ('admin', 'factory') THEN
    RAISE EXCEPTION 'Only factory staff and administrators can save Store availability';
  END IF;

  SELECT * INTO STRICT active_pipeline FROM public.sales_pipelines
    WHERE id = p_pipeline_id AND deleted_at IS NULL
    FOR UPDATE;
  IF active_pipeline.current_step::text NOT IN ('factory_order', 'purchase_order', 'completed') THEN
    RAISE EXCEPTION 'The deal has not reached Factory Order';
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

  INSERT INTO public.factory_orders (pipeline_id, status, store_items, store_balance_confirmed)
  VALUES (p_pipeline_id, 'in_production', p_store_items, true)
  ON CONFLICT (pipeline_id) DO UPDATE
    SET store_items = EXCLUDED.store_items, store_balance_confirmed = true
  RETURNING * INTO factory;

  IF purchase.id IS NOT NULL THEN
    UPDATE public.purchase_orders
      SET items = shortages, status = 'pending', pdf_url = NULL
      WHERE id = purchase.id;
  ELSIF jsonb_array_length(shortages) > 0 THEN
    INSERT INTO public.purchase_orders (pipeline_id, items)
      VALUES (p_pipeline_id, shortages);
  END IF;

  UPDATE public.sales_pipelines
     SET current_step = 'purchase_order',
         status = CASE WHEN status = 'completed' THEN 'in_progress'::public.pipeline_status ELSE status END
   WHERE id = p_pipeline_id;
  RETURN to_jsonb(factory);
END;
$$;

CREATE OR REPLACE FUNCTION public.find_or_create_pm_vendor(p_vendor jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  vendor public.pm_purchases;
  company text := nullif(btrim(p_vendor->>'company_id'), '');
  vendor_name text := nullif(btrim(p_vendor->>'site_name'), '');
BEGIN
  IF company IS NULL OR vendor_name IS NULL THEN
    RAISE EXCEPTION 'Company and vendor name are required';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('pm_vendor_directory'));
  SELECT * INTO vendor FROM public.pm_purchases
    WHERE company_id = company AND lower(btrim(site_name)) = lower(vendor_name)
    ORDER BY created_at, id LIMIT 1;
  IF FOUND THEN
    RETURN to_jsonb(vendor);
  END IF;

  INSERT INTO public.pm_purchases (
    id_no, order_type, site_name, mobile_number, address, firm_name,
    party_print_name, quotation_value, company_id, created_at, created_by
  ) VALUES (
    (SELECT coalesce(max(id_no) + 1, 1001) FROM public.pm_purchases),
    p_vendor->>'order_type', vendor_name, p_vendor->>'mobile_number',
    p_vendor->>'address', p_vendor->>'firm_name', p_vendor->>'party_print_name',
    coalesce((p_vendor->>'quotation_value')::numeric, 0), company,
    coalesce((p_vendor->>'created_at')::timestamptz, now()),
    CASE WHEN EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid())
         THEN auth.uid() END
  ) RETURNING * INTO vendor;
  RETURN to_jsonb(vendor);
END;
$$;

CREATE OR REPLACE FUNCTION public.store_dispatch_metadata(p_notes text, p_steps jsonb)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT coalesce(
    nullif(coalesce(
      substring(p_notes FROM '\[WORK_PROGRESS:(.*?):WORK_PROGRESS\]'),
      substring(p_notes FROM '\[WORK_PROGRESS:(.*)\]')
    )::jsonb, '{}'::jsonb),
    (SELECT coalesce(step->'work_progress', step)
     FROM jsonb_array_elements(coalesce(p_steps, '[]'::jsonb)) AS step
     WHERE step->>'id' = '_work_progress' OR step ? 'work_progress'
     LIMIT 1),
    '{}'::jsonb
  );
$$;

CREATE OR REPLACE FUNCTION public.store_material_key(p_name text, p_unit text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT lower(btrim(p_name)) || '||' || coalesce(nullif(lower(btrim(p_unit)), ''), 'nos');
$$;

CREATE OR REPLACE FUNCTION public.save_store_delivery_challan(
  p_pipeline_id uuid,
  p_expected_notes text,
  p_store_updated_at timestamptz,
  p_challan jsonb,
  p_is_editing boolean
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  active_pipeline public.sales_pipelines;
  factory public.factory_orders;
  purchase public.purchase_orders;
  meta jsonb;
  prior_challans jsonb;
  challans jsonb;
  matched boolean;
  new_tag text;
  caller_role text := public.get_my_role()::text;
BEGIN
  IF caller_role IS NULL OR caller_role NOT IN ('admin', 'sales_head') THEN
    RAISE EXCEPTION 'Only administrators and sales heads can issue delivery challans';
  END IF;

  SELECT * INTO STRICT active_pipeline FROM public.sales_pipelines
    WHERE id = p_pipeline_id AND deleted_at IS NULL FOR UPDATE;
  SELECT * INTO STRICT factory FROM public.factory_orders
    WHERE pipeline_id = p_pipeline_id AND deleted_at IS NULL AND store_balance_confirmed;
  IF active_pipeline.notes IS DISTINCT FROM p_expected_notes
     OR factory.updated_at IS DISTINCT FROM p_store_updated_at THEN
    RAISE EXCEPTION 'Store availability or dispatch changed. Reopen the challan and try again';
  END IF;

  SELECT * INTO purchase FROM public.purchase_orders
    WHERE pipeline_id = p_pipeline_id AND deleted_at IS NULL;
  meta := public.store_dispatch_metadata(active_pipeline.notes, active_pipeline.steps_config);
  prior_challans := coalesce(meta->'delivery_challans', '[]'::jsonb);
  SELECT coalesce(bool_or(matches), false),
         coalesce(jsonb_agg(entry ORDER BY position) FILTER (WHERE NOT matches), '[]'::jsonb)
    INTO matched, challans
    FROM (
      SELECT entry, position,
        coalesce(entry->>'id' = p_challan->>'id', false) OR
        coalesce(entry->>'challan_number' = p_challan->>'challan_number', false) AS matches
      FROM jsonb_array_elements(prior_challans) WITH ORDINALITY AS history(entry, position)
    ) AS existing;
  IF matched IS DISTINCT FROM p_is_editing THEN
    RAISE EXCEPTION 'Delivery challan changed. Reopen it and try again';
  END IF;

  IF p_challan->>'source' IS DISTINCT FROM 'store_purchase'
     OR jsonb_typeof(p_challan->'items') IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_challan->'items') = 0 THEN
    RAISE EXCEPTION 'Add at least one dispatchable Store item';
  END IF;

  IF EXISTS (
    WITH requested AS (
      SELECT public.store_material_key(line->>'name', line->>'uom') AS key,
             sum((line->>'qty')::numeric) AS qty,
             bool_and(coalesce((line->>'qty')::numeric > 0, false)) AS valid
      FROM jsonb_array_elements(p_challan->'items') AS line GROUP BY 1
    ), dispatched AS (
      SELECT public.store_material_key(line->>'name', line->>'uom') AS key,
             sum((line->>'qty')::numeric) AS qty
      FROM jsonb_array_elements(challans) AS entry
      CROSS JOIN LATERAL jsonb_array_elements(entry->'items') AS line
      WHERE entry->>'source' IS DISTINCT FROM 'boq_customer' GROUP BY 1
    ), purchased AS (
      SELECT public.store_material_key(line->>'description', line->>'unit') AS key,
             sum((line->>'purchased_qty')::numeric) AS qty
      FROM jsonb_array_elements(purchase.items) AS line
      WHERE purchase.status IN ('ordered', 'received') GROUP BY 1
    ), available AS (
      SELECT public.store_material_key(line->>'item_name', line->>'unit') AS key,
             (line->>'required_qty')::numeric AS required,
             (line->>'avail_qty')::numeric AS stock
      FROM jsonb_array_elements(factory.store_items) AS line
    )
    SELECT 1 FROM requested
    LEFT JOIN dispatched USING (key)
    LEFT JOIN purchased USING (key)
    LEFT JOIN available USING (key)
    WHERE NOT requested.valid OR available.key IS NULL OR requested.qty >
      least(available.required, available.stock + coalesce(purchased.qty, 0))
        - coalesce(dispatched.qty, 0) + 0.000000001
  ) THEN
    RAISE EXCEPTION 'One or more quantities exceed the available Store and purchased balance';
  END IF;

  IF p_is_editing THEN
    SELECT jsonb_agg(
      CASE WHEN coalesce(entry->>'id' = p_challan->>'id', false) OR
                coalesce(entry->>'challan_number' = p_challan->>'challan_number', false)
           THEN p_challan ELSE entry END ORDER BY position)
      INTO challans
      FROM jsonb_array_elements(prior_challans) WITH ORDINALITY AS history(entry, position);
  ELSE
    challans := challans || jsonb_build_array(p_challan);
  END IF;

  meta := meta || jsonb_build_object(
    'delivery_challans', challans, 'challan_generated', true,
    'site_dispatched', true, 'dispatch_ready', true, 'dispatched', true
  );
  new_tag := '[WORK_PROGRESS:' || meta::text || ':WORK_PROGRESS]';
  UPDATE public.sales_pipelines
    SET notes = btrim(
          CASE WHEN strpos(coalesce(notes, ''), ':WORK_PROGRESS]') > 0
               THEN regexp_replace(notes, '\[WORK_PROGRESS:.*?:WORK_PROGRESS\]', '')
               ELSE regexp_replace(coalesce(notes, ''), '\[WORK_PROGRESS:.*\]', '')
          END || ' ' || new_tag
        ),
        status = CASE WHEN p_is_editing AND status = 'completed' THEN 'in_progress'::public.pipeline_status ELSE status END,
        current_step = CASE WHEN p_is_editing AND status = 'completed' THEN 'purchase_order'::public.pipeline_step ELSE current_step END
    WHERE id = p_pipeline_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.check_store_deal_completion()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  factory public.factory_orders;
  meta jsonb;
BEGIN
  IF NEW.status <> 'completed' AND NEW.current_step <> 'completed' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO factory FROM public.factory_orders
    WHERE pipeline_id = NEW.id AND deleted_at IS NULL AND store_balance_confirmed;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  meta := public.store_dispatch_metadata(NEW.notes, NEW.steps_config);
  IF EXISTS (
    WITH dispatched AS (
      SELECT public.store_material_key(line->>'name', line->>'uom') AS key,
             sum((line->>'qty')::numeric) AS qty
      FROM jsonb_array_elements(coalesce(meta->'delivery_challans', '[]'::jsonb)) AS entry
      CROSS JOIN LATERAL jsonb_array_elements(entry->'items') AS line
      WHERE entry->>'source' IS DISTINCT FROM 'boq_customer' GROUP BY 1
    )
    SELECT 1 FROM jsonb_array_elements(factory.store_items) AS line
    LEFT JOIN dispatched ON dispatched.key = public.store_material_key(line->>'item_name', line->>'unit')
    WHERE (line->>'required_qty')::numeric - coalesce(dispatched.qty, 0) > 0.000000001
  ) OR EXISTS (
    SELECT 1 FROM public.purchase_orders AS purchase
    CROSS JOIN LATERAL jsonb_array_elements(purchase.items) AS line
    WHERE purchase.pipeline_id = NEW.id AND purchase.deleted_at IS NULL
      AND (line->>'qty')::numeric - coalesce((line->>'purchased_qty')::numeric, 0) > 0.000000001
  ) THEN
    RAISE EXCEPTION 'All material must be purchased and dispatched before completing the deal';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER sales_pipelines_check_store_deal_completion
  BEFORE UPDATE OF status, current_step, notes ON public.sales_pipelines
  FOR EACH ROW EXECUTE FUNCTION public.check_store_deal_completion();

REVOKE ALL ON FUNCTION public.save_factory_store_balance(uuid, jsonb, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.find_or_create_pm_vendor(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.save_store_delivery_challan(uuid, text, timestamptz, jsonb, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_factory_store_balance(uuid, jsonb, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.find_or_create_pm_vendor(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_store_delivery_challan(uuid, text, timestamptz, jsonb, boolean) TO authenticated;
