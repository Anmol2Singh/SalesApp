-- ============================================================
-- IZYHEAT Store / Warehouse Module
-- 1. public.warehouses (Store Name, Location, Active/Inactive)
-- 2. public.warehouse_items (Items from inventory_items + qty)
-- 3. public.warehouse_stock_transactions (UPI-style timeline ledger)
-- 4. RPC: deduct_warehouse_stock_for_deal() for auto-deduction
--    when a deal approves/confirms its store items step.
-- ============================================================
begin;

-- 1. Warehouses / Stores master table
create table if not exists public.warehouses (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  location   text not null,
  is_active  boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Warehouse items (unique item name per store, qty >= 0)
create table if not exists public.warehouse_items (
  id                uuid primary key default gen_random_uuid(),
  warehouse_id      uuid not null references public.warehouses(id) on delete cascade,
  inventory_item_id uuid references public.inventory_items(id) on delete set null,
  item_name         text not null,
  hsn_sac           text,
  uom               text not null default 'NOS',
  quantity          numeric(14, 2) not null default 0 check (quantity >= 0),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create unique index if not exists idx_warehouse_items_unique_name
  on public.warehouse_items (warehouse_id, lower(btrim(item_name)));

create index if not exists idx_warehouse_items_warehouse
  on public.warehouse_items (warehouse_id);

create index if not exists idx_warehouse_items_inv_id
  on public.warehouse_items (inventory_item_id);

-- 3. Warehouse stock transactions (UPI-style audit timeline)
create table if not exists public.warehouse_stock_transactions (
  id                uuid primary key default gen_random_uuid(),
  warehouse_id      uuid not null references public.warehouses(id) on delete cascade,
  warehouse_item_id uuid not null references public.warehouse_items(id) on delete cascade,
  transaction_type  text not null check (transaction_type in ('added', 'manual_edit', 'deal_deduction', 'excel_import')),
  previous_qty      numeric(14, 2) not null default 0,
  change_qty        numeric(14, 2) not null default 0,
  new_qty           numeric(14, 2) not null default 0,
  reference_type    text,
  reference_id      uuid,
  reference_label   text,
  notes             text,
  created_by        uuid references public.profiles(id) on delete set null,
  created_by_name   text,
  created_at        timestamptz not null default now()
);

create index if not exists idx_wst_item_created
  on public.warehouse_stock_transactions (warehouse_item_id, created_at desc);

create index if not exists idx_wst_warehouse_created
  on public.warehouse_stock_transactions (warehouse_id, created_at desc);

-- 4. Enable RLS
alter table public.warehouses enable row level security;
alter table public.warehouse_items enable row level security;
alter table public.warehouse_stock_transactions enable row level security;

-- Authenticated read access
drop policy if exists warehouses_read on public.warehouses;
create policy warehouses_read on public.warehouses
  for select to authenticated using (true);

drop policy if exists warehouse_items_read on public.warehouse_items;
create policy warehouse_items_read on public.warehouse_items
  for select to authenticated using (true);

drop policy if exists warehouse_stock_tx_read on public.warehouse_stock_transactions;
create policy warehouse_stock_tx_read on public.warehouse_stock_transactions
  for select to authenticated using (true);

-- Write access for admin, super_admin, manager, factory
drop policy if exists warehouses_write on public.warehouses;
create policy warehouses_write on public.warehouses
  for all to authenticated
  using (public.get_my_role()::text in ('admin', 'super_admin', 'manager', 'factory'))
  with check (public.get_my_role()::text in ('admin', 'super_admin', 'manager', 'factory'));

drop policy if exists warehouse_items_write on public.warehouse_items;
create policy warehouse_items_write on public.warehouse_items
  for all to authenticated
  using (public.get_my_role()::text in ('admin', 'super_admin', 'manager', 'factory'))
  with check (public.get_my_role()::text in ('admin', 'super_admin', 'manager', 'factory'));

drop policy if exists warehouse_stock_tx_insert on public.warehouse_stock_transactions;
create policy warehouse_stock_tx_insert on public.warehouse_stock_transactions
  for insert to authenticated
  with check (public.get_my_role()::text in ('admin', 'super_admin', 'manager', 'factory'));

-- 5. RPC: Auto-deduct warehouse stock when a Deal confirms/approves Store Items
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
  v_need numeric;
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
    v_need := coalesce((v_line->>'avail_qty')::numeric, 0);
    if v_item_name = '' or v_need <= 0 or coalesce((v_line->>'is_available')::boolean, false) is false then
      continue;
    end if;

    v_rem := v_need;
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
        'Auto-deducted upon Store Items approval',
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
