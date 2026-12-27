-- ============================================================
-- IZYHEAT Staff Attendance — Office Weekly Off Days & Overtime
-- 1. Move weekly off days from Shifts to Offices (multi-select ISO weekdays 1..7)
-- 2. Teams automatically follow their assigned Office's off_days
-- 3. Allow check-in & check-out even on off days, marking all worked time as Overtime
-- ============================================================
begin;
set local search_path = staff_attendance, pg_catalog;

-- 1. Add off_days column to office_locations (1=Mon .. 7=Sun)
alter table office_locations
  add column if not exists off_days integer[] not null default '{}'::integer[];

-- 2. Update staff_attendance_configure('office', ...) to save off_days
create or replace function public.staff_attendance_configure(p_action text, p_data jsonb)
returns uuid language plpgsql security definer set search_path = pg_catalog, staff_attendance as $$
declare
  uid uuid := auth.uid();
  target uuid; mgr uuid; location uuid; shift uuid;
  title text := trim(p_data->>'name');
  lat double precision; lng double precision;
  radius integer; starts time; ends time; grace integer; hours numeric;
  v_off_days integer[];
  prior employee_profiles;
begin
  if access_for(uid) is distinct from 'admin' then raise exception 'Admin access required.'; end if;
  if p_action in ('office','shift') and coalesce(title,'')='' then raise exception 'Name required.'; end if;

  if p_action='office' then
    lat := (p_data->>'lat')::double precision;
    lng := (p_data->>'lng')::double precision;
    radius := (p_data->>'radius')::integer;
    select coalesce(array_agg(distinct d::int order by d::int), '{}'::int[])
      into v_off_days
    from jsonb_array_elements_text(coalesce(p_data->'off_days', '[]'::jsonb)) as d
    where d::int between 1 and 7;

    if lat is null or lng is null or radius is null or lat not between -90 and 90 or lng not between -180 and 180
      or radius not between 10 and 5000 or coalesce(trim(p_data->>'address'),'')='' then
      raise exception 'Invalid office details.';
    end if;
    perform pg_advisory_xact_lock(hashtext('att.office.'||lower(title)));
    if exists(select 1 from office_locations where lower(name)=lower(title) and is_active) then
      raise exception 'Office name already in use.';
    end if;
    insert into office_locations(name, address, latitude, longitude, geofence_radius_meters, off_days)
      values(title, trim(p_data->>'address'), lat, lng, radius, v_off_days)
      returning id into target;
  elsif p_action='shift' then
    starts := (p_data->>'start')::time;
    ends := (p_data->>'end')::time;
    grace := (p_data->>'grace')::integer;
    hours := (p_data->>'hours')::numeric;
    if starts is null or ends is null or grace is null or hours is null or starts>=ends
      or grace not between 0 and 120 or hours<=0 or hours>extract(epoch from ends-starts)/3600
      or (coalesce((p_data->>'flexible_start')::boolean,false) and
        extract(epoch from starts)+grace*60+hours*3600>=86400)
      then raise exception 'Check shift hours and grace period.'; end if;
    perform pg_advisory_xact_lock(hashtext('att.shift.'||lower(title)));
    if exists(select 1 from employee_shifts where lower(name)=lower(title) and is_active) then
      raise exception 'Shift name already in use.';
    end if;
    insert into employee_shifts(name, start_time, end_time, grace_period_minutes, required_hours,
        break_duration_minutes, flexible_start, sunday_off)
      values(title, starts, ends, grace, hours, 0,
        coalesce((p_data->>'flexible_start')::boolean,false), false)
      returning id into target;
  elsif p_action='assign' then
    target := (p_data->>'id')::uuid;
    mgr := (p_data->>'manager_id')::uuid;
    location := (p_data->>'office_id')::uuid;
    shift := (p_data->>'shift_id')::uuid;
    if access_for(target) is null or not exists(select 1 from office_locations where id=location and is_active)
      or not exists(select 1 from employee_shifts where id=shift and is_active) then
      raise exception 'Select active staff, office and shift.';
    end if;
    if mgr is not null and (mgr=target or coalesce(access_for(mgr),'') not in ('manager','admin')) then
      raise exception 'Invalid manager.';
    end if;
    perform pg_advisory_xact_lock(hashtext('att.staff.'||target::text));
    select * into prior from employee_profiles where id=target for update;
    if prior.updated_at is distinct from (p_data->>'updated_at')::timestamptz then
      raise exception 'Assignment changed. Refresh and retry.';
    end if;
    if exists(select 1 from attendance_records where employee_id=target and check_in_time>now()-interval '24 hours' and check_out_time is null)
      then raise exception 'Wait until the current shift is closed.'; end if;
    insert into employee_profiles(id, employee_code, office_location_id, shift_id, reporting_manager_id, attendance_optional)
      values(target, 'EMP-'||upper(left(target::text,8)), location, shift, mgr,
        coalesce((p_data->>'attendance_optional')::boolean, prior.attendance_optional, false))
      on conflict(id) do update set
        office_location_id=excluded.office_location_id,
        shift_id=excluded.shift_id,
        reporting_manager_id=excluded.reporting_manager_id,
        attendance_optional=excluded.attendance_optional,
        updated_at=now();
  else raise exception 'Unknown setup action.'; end if;

  insert into attendance_audit_logs(actor_id, action, entity_type, entity_id, details)
    values(uid, p_action, 'setup', target, jsonb_build_object('previous', to_jsonb(prior), 'input', p_data));
  return target;
end $$;

-- 3. Update staff_attendance_edit('office', ...) to persist off_days
create or replace function public.staff_attendance_edit(p_action text, p_data jsonb)
returns uuid language plpgsql security definer set search_path = pg_catalog, staff_attendance as $$
declare
  actor uuid := auth.uid();
  previous uuid; replacement uuid; affected int;
  site office_locations; sh employee_shifts; snapshot jsonb;
  title text := trim(p_data->>'name');
  address_text text := trim(p_data->>'address');
  lat double precision; lng double precision; radius int;
  v_off_days int[];
  starts time; ends time; hours numeric; grace int; flex boolean;
begin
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
    select coalesce(array_agg(distinct d::int order by d::int), '{}'::int[])
      into v_off_days
    from jsonb_array_elements_text(coalesce(p_data->'off_days', to_jsonb(site.off_days))) as d
    where d::int between 1 and 7;

    if nullif(address_text,'') is null or lat is null or lng is null or radius is null
      or lat not between -90 and 90 or lng not between -180 and 180 or radius not between 10 and 5000
      then raise exception 'Invalid office details.'; end if;
    if exists(select 1 from office_locations where id<>previous and is_active and lower(name)=lower(title))
      then raise exception 'Office name already in use.'; end if;
    if (site.name, site.address, site.latitude, site.longitude, site.geofence_radius_meters, site.off_days)
        is not distinct from (title, address_text, lat, lng, radius, v_off_days) then return previous; end if;
  else
    select * into sh from employee_shifts where id=previous and is_active for update;
    if not found then raise exception 'Shift changed. Refresh setup and retry.'; end if;
    snapshot := to_jsonb(sh);
    starts := (p_data->>'start')::time;
    ends := (p_data->>'end')::time;
    hours := (p_data->>'hours')::numeric;
    grace := (p_data->>'grace')::int;
    flex := coalesce((p_data->>'flexible_start')::boolean, sh.flexible_start);
    if starts is null or ends is null or grace is null or hours is null or starts>=ends
      or grace not between 0 and 120 or hours<0.01 or hours<>round(hours,2)
      or hours>extract(epoch from ends-starts)/3600
      or (flex and extract(epoch from starts)+grace*60+hours*3600>=86400)
      then raise exception 'Check shift hours and grace period.'; end if;
    if exists(select 1 from employee_shifts where id<>previous and is_active and lower(name)=lower(title))
      then raise exception 'Shift name already in use.'; end if;
    if (sh.name, sh.start_time, sh.end_time, sh.required_hours, sh.grace_period_minutes, sh.flexible_start, sh.sunday_off)
        is not distinct from (title, starts, ends, hours, grace, flex, false) then return previous; end if;
  end if;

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
    insert into office_locations(name, address, latitude, longitude, geofence_radius_meters, off_days)
      values(title, address_text, lat, lng, radius, v_off_days)
      returning id into replacement;
    update office_locations set is_active=false, updated_at=now() where id=previous;
    update employee_profiles set office_location_id=replacement, updated_at=now() where office_location_id=previous;
    update attendance_teams set office_location_id=replacement, updated_at=now() where office_location_id=previous;
    update attendance_team_members set office_location_id=replacement where office_location_id=previous;
  else
    insert into employee_shifts(name, start_time, end_time, required_hours, grace_period_minutes,
        flexible_start, sunday_off, allow_overtime, break_duration_minutes)
      values(title, starts, ends, hours, grace, flex, false, sh.allow_overtime, sh.break_duration_minutes)
      returning id into replacement;
    update employee_shifts set is_active=false where id=previous;
    update employee_profiles set shift_id=replacement, updated_at=now() where shift_id=previous;
  end if;
  get diagnostics affected = row_count;
  insert into attendance_audit_logs(actor_id, action, entity_type, entity_id, details)
    values(actor, 'edit_'||p_action, 'setup', replacement, jsonb_build_object(
      'previous', snapshot, 'assigned_staff', affected, 'input', p_data));
  return replacement;
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format or numeric_value_out_of_range
  then raise exception 'Check the office or shift fields.';
end $$;

-- 4. Update staff_attendance_punch: allow check-in/out on office off days & count ALL worked minutes as Overtime
create or replace function public.staff_attendance_punch(
  p_event text,
  p_lat double precision,
  p_lng double precision,
  p_accuracy double precision,
  p_record uuid default null,
  p_target_employee_id uuid default null
)
returns void language plpgsql security definer set search_path = pg_catalog, staff_attendance as $$
declare
  actor_uid uuid := auth.uid();
  target_uid uuid := coalesce(p_target_employee_id, actor_uid);
  stamp timestamptz := now();
  today date := (stamp at time zone 'Asia/Kolkata')::date;
  emp employee_profiles;
  site office_locations;
  sh employee_shifts;
  rec attendance_records;
  metres double precision := null;
  minutes integer;
  late boolean := false;
  d double precision;
  v_anywhere boolean := false;
  v_office_id uuid;
  v_addr text;
  v_leader_name text;
  v_is_off_day boolean := false;
begin
  if access_for(actor_uid) is null then raise exception 'Attendance access unavailable.'; end if;

  if target_uid = actor_uid then
    select lp.full_name into v_leader_name
    from attendance_team_members m
    join attendance_teams t on t.id = m.team_id and t.is_active
    join public.profiles lp on lp.id = t.leader_id
    where m.employee_id = actor_uid
      and t.leader_id is not null
      and t.leader_id <> actor_uid
    order by m.created_at desc
    limit 1;

    if v_leader_name is not null then
      raise exception 'Your attendance is managed by your team leader (%).', v_leader_name;
    end if;
  else
    if not exists (
      select 1
      from attendance_team_members m
      join attendance_teams t on t.id = m.team_id and t.is_active
      where t.leader_id = actor_uid
        and m.employee_id = target_uid
    ) then
      raise exception 'Only the assigned team leader can mark attendance for this member.';
    end if;
  end if;

  select * into emp from employee_profiles where id = target_uid and is_active for update;
  if not found then raise exception 'Ask the administrator to assign an office and shift for this employee.'; end if;
  if p_event is null or p_event not in ('check_in','check_out','break_start','break_end') then
    raise exception 'Invalid action.';
  end if;
  if p_lat is null or p_lng is null or p_accuracy is null or p_lat not between -90 and 90
      or p_lng not between -180 and 180 or not (p_accuracy > 0 and p_accuracy <= 500) then
    raise exception 'A valid GPS location is required. Enable location and retry.';
  end if;

  select * into rec from attendance_records where employee_id = target_uid and
    (attendance_date = today or (attendance_date = today - 1 and check_in_time > stamp - interval '24 hours' and check_out_time is null))
    order by attendance_date desc limit 1 for update;

  if p_event = 'check_in' then
    if rec.id is not null then raise exception 'Attendance already recorded. Refresh to see today’s status.'; end if;
  elsif rec.id is null or rec.id is distinct from p_record or rec.check_out_time is not null or rec.check_in_time is null then
    raise exception 'No matching open shift. Refresh attendance.';
  end if;

  select r.allow_anywhere, r.office_id into v_anywhere, v_office_id from resolve_check_in_rule(target_uid) r;
  select * into sh from employee_shifts where id = coalesce(rec.shift_id, emp.shift_id) and is_active;
  if sh.id is null then raise exception 'An active shift is required.'; end if;

  select * into site from office_locations where id = coalesce(rec.office_location_id, v_office_id, emp.office_location_id) and is_active;

  -- Check whether the effective attendance date is a weekly off for this office / team
  v_is_off_day := site.id is not null
    and (extract(isodow from coalesce(rec.attendance_date, today))::int = any(coalesce(site.off_days, '{}'::int[])));

  if not coalesce(v_anywhere, false) then
    if site.id is null then raise exception 'An active office location is required.'; end if;
    if p_accuracy > 150 or p_accuracy > site.geofence_radius_meters then
      raise exception 'Location accuracy is too low for this office.';
    end if;
    d := sin(radians(p_lat - site.latitude) / 2)^2
       + cos(radians(site.latitude)) * cos(radians(p_lat)) * sin(radians(p_lng - site.longitude) / 2)^2;
    metres := 12742000 * asin(sqrt(least(1, greatest(0, d))));
    if metres > site.geofence_radius_meters then
      raise exception 'Outside the assigned office radius (% m).', site.geofence_radius_meters;
    end if;
    v_addr := site.address;
  else
    if site.id is not null then
      d := sin(radians(p_lat - site.latitude) / 2)^2
         + cos(radians(site.latitude)) * cos(radians(p_lat)) * sin(radians(p_lng - site.longitude) / 2)^2;
      metres := 12742000 * asin(sqrt(least(1, greatest(0, d))));
    end if;
    v_addr := format('Anywhere (%s, %s)', round(p_lat::numeric, 5), round(p_lng::numeric, 5));
  end if;

  if p_event = 'check_in' then
    if today < emp.joining_date then raise exception 'Attendance has not started yet.'; end if;
    if not v_is_off_day then
      if sh.flexible_start and stamp < ((today + sh.start_time) at time zone 'Asia/Kolkata') then
        raise exception 'Check-in opens at % IST.', to_char(sh.start_time, 'HH24:MI');
      end if;
      late := stamp > ((today + sh.start_time) at time zone 'Asia/Kolkata') + make_interval(mins => sh.grace_period_minutes);
    else
      late := false;
    end if;

    insert into attendance_records(
      employee_id, attendance_date, office_location_id, shift_id, check_in_time,
      check_in_lat, check_in_lng, check_in_accuracy, check_in_distance_meters, check_in_address,
      is_late, status, notes
    ) values (
      target_uid, today, site.id, sh.id, stamp,
      p_lat, p_lng, p_accuracy, metres, v_addr,
      late, (case when late then 'late' else 'present' end)::attendance_status,
      case when v_is_off_day then 'Off day · Overtime' else null end
    ) returning * into rec;
  elsif p_event = 'break_start' then
    if rec.break_started_at is not null then raise exception 'Break already started.'; end if;
    update attendance_records set break_started_at = stamp, updated_at = stamp where id = rec.id;
  elsif p_event = 'break_end' then
    if rec.break_started_at is null then raise exception 'No active break.'; end if;
    update attendance_records
      set break_seconds = break_seconds + greatest(0, floor(extract(epoch from stamp - break_started_at))::int),
          break_started_at = null,
          updated_at = stamp
      where id = rec.id;
  else
    if rec.break_started_at is not null then raise exception 'End the break before checking out.'; end if;
    minutes := greatest(0, floor((extract(epoch from stamp - rec.check_in_time) - rec.break_seconds) / 60)::int);
    update attendance_records set
      check_out_time = stamp,
      check_out_lat = p_lat,
      check_out_lng = p_lng,
      check_out_distance_meters = metres,
      check_out_accuracy = p_accuracy,
      check_out_address = v_addr,
      total_working_minutes = minutes,
      overtime_minutes = case
        when v_is_off_day then minutes
        when sh.allow_overtime then greatest(0, minutes - round(sh.required_hours * 60)::int)
        else 0
      end,
      is_early_departure = case
        when v_is_off_day then false
        when sh.flexible_start then minutes < round(sh.required_hours * 60)::int
        else stamp < ((rec.attendance_date + sh.end_time) at time zone 'Asia/Kolkata')
      end,
      status = case
        when v_is_off_day then 'present'::attendance_status
        when minutes < sh.required_hours * 30 then 'half_day'::attendance_status
        else rec.status
      end,
      updated_at = stamp
      where id = rec.id;
  end if;

  insert into attendance_events(employee_id, attendance_record_id, event_type, event_time, latitude, longitude, accuracy, distance_meters, office_location_id)
    values (target_uid, rec.id, p_event::attendance_event_type, stamp, p_lat, p_lng, p_accuracy, metres, site.id);

  if target_uid <> actor_uid then
    insert into attendance_audit_logs(actor_id, action, entity_type, entity_id, details)
      values (actor_uid, 'leader_' || p_event, 'attendance_record', rec.id,
        jsonb_build_object('target_employee_id', target_uid, 'event', p_event, 'is_off_day', v_is_off_day));
  end if;
end $$;

commit;
