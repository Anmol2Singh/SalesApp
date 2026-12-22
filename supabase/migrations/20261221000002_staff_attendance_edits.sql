-- Requires 20261221000001_staff_attendance.sql. No existing rows change on install.
begin;
set local lock_timeout = '3s';
set local search_path = pg_catalog, staff_attendance;

-- Serialize a concurrent assignment with retirement of its office or shift.
create or replace function staff_attendance.check_assignment()
returns trigger language plpgsql set search_path = pg_catalog, staff_attendance as $$
begin
  if new.office_location_id is not null then
    perform 1 from office_locations where id=new.office_location_id and is_active for share;
    if not found then raise exception 'Office changed. Refresh setup and retry.'; end if;
  end if;
  if new.shift_id is not null then
    perform 1 from employee_shifts where id=new.shift_id and is_active for share;
    if not found then raise exception 'Shift changed. Refresh setup and retry.'; end if;
  end if;
  return new;
end $$;
revoke all on function staff_attendance.check_assignment() from public, anon, authenticated;
create or replace trigger staff_attendance_validate_assignment
before insert or update of office_location_id,shift_id on staff_attendance.employee_profiles
for each row execute function staff_attendance.check_assignment();

-- The previous row ID is the version token. Only future punches use the new row.
create or replace function public.staff_attendance_edit(p_action text, p_data jsonb)
returns uuid language plpgsql security definer set search_path = pg_catalog, staff_attendance as $$
declare
  actor uuid := auth.uid();
  previous uuid; replacement uuid; affected int;
  site office_locations; sh employee_shifts; snapshot jsonb;
  title text := trim(p_data->>'name');
  address_text text := trim(p_data->>'address');
  lat double precision; lng double precision; radius int;
  starts time; ends time; hours numeric; grace int; flex boolean; sunday boolean;
begin
  -- access_for maps only active admin / super_admin application roles to admin.
  if access_for(actor) is distinct from 'admin' then raise exception 'Admin access required.'; end if;
  if p_action is null or p_action not in ('office','shift') or nullif(title,'') is null then
    raise exception 'Select an office or shift and enter its name.';
  end if;
  previous := (p_data->>'id')::uuid;
  perform pg_advisory_xact_lock(hashtext('att.'||p_action||'.'||lower(title)));
  if p_action='office' then
    select * into site from office_locations where id=previous and is_active for update;
    if not found then raise exception 'Office changed. Refresh setup and retry.'; end if;
    snapshot := to_jsonb(site);
    lat := (p_data->>'lat')::double precision;
    lng := (p_data->>'lng')::double precision;
    radius := (p_data->>'radius')::int;
    if nullif(address_text,'') is null or lat is null or lng is null or radius is null
      or lat not between -90 and 90 or lng not between -180 and 180 or radius not between 10 and 5000
      then raise exception 'Invalid office details.'; end if;
    if exists(select 1 from office_locations where id<>previous and is_active and lower(name)=lower(title))
      then raise exception 'Office name already in use.'; end if;
    if (site.name,site.address,site.latitude,site.longitude,site.geofence_radius_meters)
        is not distinct from (title,address_text,lat,lng,radius) then return previous; end if;
  else
    select * into sh from employee_shifts where id=previous and is_active for update;
    if not found then raise exception 'Shift changed. Refresh setup and retry.'; end if;
    snapshot := to_jsonb(sh);
    starts := (p_data->>'start')::time;
    ends := (p_data->>'end')::time;
    hours := (p_data->>'hours')::numeric;
    grace := (p_data->>'grace')::int;
    flex := coalesce((p_data->>'flexible_start')::boolean,sh.flexible_start);
    sunday := coalesce((p_data->>'sunday_off')::boolean,sh.sunday_off);
    if starts is null or ends is null or grace is null or hours is null or starts>=ends
      or grace not between 0 and 120 or hours<0.01 or hours<>round(hours,2)
      or hours>extract(epoch from ends-starts)/3600
      or (flex and extract(epoch from starts)+grace*60+hours*3600>=86400)
      then raise exception 'Check shift hours and grace period.'; end if;
    if exists(select 1 from employee_shifts where id<>previous and is_active and lower(name)=lower(title))
      then raise exception 'Shift name already in use.'; end if;
    if (sh.name,sh.start_time,sh.end_time,sh.required_hours,sh.grace_period_minutes,sh.flexible_start,sh.sunday_off)
        is not distinct from (title,starts,ends,hours,grace,flex,sunday) then return previous; end if;
  end if;

  -- Punch and request RPCs acquire the same employee locks first.
  perform 1 from employee_profiles e where
    (p_action='office' and e.office_location_id=previous) or (p_action='shift' and e.shift_id=previous)
    order by e.id for update;
  if exists(select 1 from attendance_records r where r.check_out_time is null
    and r.check_in_time>now()-interval '24 hours' and
    ((p_action='office' and r.office_location_id=previous) or (p_action='shift' and r.shift_id=previous)))
    then raise exception 'Wait for active shifts to close before editing.'; end if;
  if exists(select 1 from attendance_correction_requests c join employee_profiles e on e.id=c.employee_id
    where c.status='pending' and c.attendance_record_id is null and
    ((p_action='office' and e.office_location_id=previous) or (p_action='shift' and e.shift_id=previous)))
    then raise exception 'Review pending missing punches before editing.'; end if;

  if p_action='office' then
    insert into office_locations(name,address,latitude,longitude,geofence_radius_meters)
      values(title,address_text,lat,lng,radius) returning id into replacement;
    update office_locations set is_active=false,updated_at=now() where id=previous;
    update employee_profiles set office_location_id=replacement,updated_at=now() where office_location_id=previous;
  else
    insert into employee_shifts(name,start_time,end_time,required_hours,grace_period_minutes,
        flexible_start,sunday_off,allow_overtime,break_duration_minutes)
      values(title,starts,ends,hours,grace,flex,sunday,sh.allow_overtime,sh.break_duration_minutes)
      returning id into replacement;
    update employee_shifts set is_active=false where id=previous;
    update employee_profiles set shift_id=replacement,updated_at=now() where shift_id=previous;
  end if;
  get diagnostics affected = row_count;
  insert into attendance_audit_logs(actor_id,action,entity_type,entity_id,details)
    values(actor,'edit_'||p_action,'setup',replacement,jsonb_build_object(
      'previous',snapshot,'assigned_staff',affected,'input',p_data));
  return replacement;
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format or numeric_value_out_of_range
  then raise exception 'Check the office or shift fields.';
end $$;
revoke all on function public.staff_attendance_edit(text,jsonb) from public, anon;
grant execute on function public.staff_attendance_edit(text,jsonb) to authenticated;
commit;
