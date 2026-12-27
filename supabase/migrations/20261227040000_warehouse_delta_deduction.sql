-- ============================================================
-- IZYHEAT Store / Warehouse — Delta-Based Deal Stock Deduction
-- Makes deduct_warehouse_stock_for_deal() idempotent so adding a
-- new BOQ and re-saving Store Items NEVER double-deducts items
-- that were already deducted for the same deal/pipeline.
-- ============================================================
begin;

create or replace function public.deduct_warehouse_stock_for_deal(
  p_pipeline_id uuid,
  p_store_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_caller_name text;
  v_role text := public.get_my_role()::text;
  v_deal_label text;
  v_line jsonb;
  v_item_name text;
  v_target_avail numeric;
  v_already_deducted numeric;
  v_delta numeric;
  v_rem numeric;
  v_take numeric;
  v_wi record;
  v_deducted_total numeric := 0;
  v_tx_count int := 0;
begin
  if v_role is null or v_role not in ('admin', 'super_admin', 'manager', 'factory') then
    raise exception 'Permission denied to deduct store stock.';
  end if;

  select full_name into v_caller_name from public.profiles where id = v_caller;
  select coalesce(p.deal_id, 'Deal') || coalesce(' · ' || c.company_name, '')
    into v_deal_label
  from public.sales_pipelines p
  left join public.customers c on c.id = p.customer_id
  where p.id = p_pipeline_id;

  if jsonb_typeof(p_store_items) is distinct from 'array' then
    return jsonb_build_object('deducted_total', 0, 'transactions', 0);
  end if;

  for v_line in select * from jsonb_array_elements(p_store_items)
  loop
    v_item_name := btrim(coalesce(v_line->>'item_name', ''));
    if v_item_name = '' or coalesce((v_line->>'is_available')::boolean, false) is false then
      continue;
    end if;

    v_target_avail := coalesce((v_line->>'avail_qty')::numeric, 0);
    if v_target_avail <= 0 then
      continue;
    end if;

    -- Sum how much of this item was ALREADY deducted for this exact pipeline
    select coalesce(sum(-t.change_qty), 0)
      into v_already_deducted
    from public.warehouse_stock_transactions t
    join public.warehouse_items wi on wi.id = t.warehouse_item_id
    where t.reference_type = 'pipeline'
      and t.reference_id = p_pipeline_id
      and t.transaction_type = 'deal_deduction'
      and lower(btrim(wi.item_name)) = lower(v_item_name);

    -- Only deduct the EXTRA delta beyond what was already taken for this deal
    v_delta := v_target_avail - coalesce(v_already_deducted, 0);
    if v_delta <= 0 then
      continue;
    end if;

    v_rem := v_delta;
    for v_wi in
      select wi.id, wi.warehouse_id, wi.quantity
      from public.warehouse_items wi
      join public.warehouses w on w.id = wi.warehouse_id and w.is_active
      where lower(btrim(wi.item_name)) = lower(v_item_name)
        and wi.quantity > 0
      order by wi.quantity desc, wi.created_at asc
      for update
    loop
      exit when v_rem <= 0;
      v_take := least(v_wi.quantity, v_rem);
      if v_take <= 0 then
        continue;
      end if;

      update public.warehouse_items
        set quantity = quantity - v_take,
            updated_at = now()
      where id = v_wi.id;

      insert into public.warehouse_stock_transactions (
        warehouse_id, warehouse_item_id, transaction_type,
        previous_qty, change_qty, new_qty,
        reference_type, reference_id, reference_label, notes,
        created_by, created_by_name
      ) values (
        v_wi.warehouse_id, v_wi.id, 'deal_deduction',
        v_wi.quantity, -v_take, v_wi.quantity - v_take,
        'pipeline', p_pipeline_id, coalesce(v_deal_label, 'Deal'),
        case
          when v_already_deducted > 0 then 'Additional BOQ deduction (delta only)'
          else 'Auto-deducted upon Store Items approval'
        end,
        v_caller, v_caller_name
      );

      v_rem := v_rem - v_take;
      v_deducted_total := v_deducted_total + v_take;
      v_tx_count := v_tx_count + 1;
    end loop;
  end loop;

  return jsonb_build_object(
    'deducted_total', v_deducted_total,
    'transactions', v_tx_count
  );
end;
$$;

revoke all on function public.deduct_warehouse_stock_for_deal(uuid, jsonb) from public;
grant execute on function public.deduct_warehouse_stock_for_deal(uuid, jsonb) to authenticated;

commit;
