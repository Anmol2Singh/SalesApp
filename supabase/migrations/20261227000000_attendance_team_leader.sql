-- ============================================================
-- IZYHEAT Staff Attendance — Team Leader Check-in & Check-out
-- 1. Optional leader_id on attendance_teams
-- 2. If a team has a leader assigned, ONLY the leader can
--    check in / check out each member individually.
-- 3. If no leader is assigned, members check in independently.
-- 4. Exposes managed_by_leader and led_teams in staff_attendance_home()
-- ============================================================
begin;
set local search_path = staff_attendance, pg_catalog;

-- 1. Add optional leader_id to attendance_teams
alter table attendance_teams
  add column if not exists leader_id uuid;

-- 2. Update staff_attendance_home() to include managed_by_leader & led_teams
create or replace function public.staff_attendance_home()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, staff_attendance as $$
declare
  uid uuid := auth.uid();
  stamp timestamptz := now();
  today date := (stamp at time zone 'Asia/Kolkata')::date;
  level_name text := access_for(uid);
  v_anywhere boolean := false;
  v_office_id uuid;
  v_managed_by jsonb;
  v_led_teams jsonb;
begin
  if level_name is null then raise exception 'Attendance access unavailable.'; end if;
  select r.allow_anywhere, r.office_id into v_anywhere, v_office_id from resolve_check_in_rule(uid) r;

  -- Check if user belongs to an active team managed by another leader
  select jsonb_build_object(
    'team_id', t.id,
    'team_name', t.name,
    'leader_id', t.leader_id,
    'leader_name', lp.full_name
  ) into v_managed_by
  from attendance_team_members m
  join attendance_teams t on t.id = m.team_id and t.is_active
  join public.profiles lp on lp.id = t.leader_id
  where m.employee_id = uid
    and t.leader_id is not null
    and t.leader_id <> uid
  order by m.created_at desc
  limit 1;

  -- Teams led by the current user, with each member's resolved rule and today's record
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', t.id,
    'name', t.name,
    'description', t.description,
    'allow_anywhere', t.allow_anywhere,
    'office_location_id', t.office_location_id,
    'office_name', o.name,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
        'employee_id', m.employee_id,
        'full_name', p.full_name,
        'employee_code', coalesce(e.employee_code, 'Unassigned'),
        'allow_anywhere', coalesce(mr.allow_anywhere, false),
        'office_location_id', coalesce(mr.office_id, e.office_location_id),
        'office_name', mo.name,
        'office_radius', coalesce(mo.geofence_radius_meters, 150),
        'shift_id', sh.id,
        'shift_name', sh.name,
        'sunday_off', coalesce(sh.sunday_off, false),
        'ready', (coalesce(e.is_active, false) and (mo.id is not null or coalesce(mr.allow_anywhere, false)) and sh.id is not null),
        'record', (
          select to_jsonb(r) from attendance_records r
          where r.employee_id = m.employee_id
            and (r.attendance_date = today or (r.attendance_date = today - 1 and r.check_in_time > stamp - interval '24 hours' and r.check_out_time is null))
          order by r.attendance_date desc
          limit 1
        )
      ) order by p.full_name)
      from attendance_team_members m
      join public.profiles p on p.id = m.employee_id
      left join employee_profiles e on e.id = m.employee_id
      left join lateral resolve_check_in_rule(m.employee_id) mr on true
      left join office_locations mo on mo.id = coalesce(mr.office_id, e.office_location_id) and mo.is_active
      left join employee_shifts sh on sh.id = e.shift_id and sh.is_active
      where m.team_id = t.id
    ), '[]'::jsonb)
  ) order by t.name), '[]'::jsonb) into v_led_teams
  from attendance_teams t
  left join office_locations o on o.id = t.office_location_id
  where t.is_active and t.leader_id = uid;

  return jsonb_build_object(
    'day', today,
    'now', stamp,
    'role', level_name,
    'allow_anywhere', coalesce(v_anywhere, false),
    'managed_by_leader', v_managed_by,
    'led_teams', v_led_teams,
    'employee', (select coalesce(to_jsonb(e), '{}'::jsonb) || jsonb_build_object(
        'id', p.id,
        'full_name', p.full_name,
        'attendance_role', level_name,
        'employee_code', coalesce(e.employee_code, 'Unassigned'),
        'office_location_id', coalesce(v_office_id, e.office_location_id),
        'department_name', d.name,
        'manager_name', (select m.full_name from public.profiles m where m.id = e.reporting_manager_id))
      from public.profiles p
      left join employee_profiles e on p.id = e.id
      left join departments d on d.id = e.department_id
      where p.id = uid),
    'office', (select to_jsonb(o) from office_locations o
      left join employee_profiles e on e.id = uid
      where o.id = coalesce(v_office_id, e.office_location_id) and o.is_active),
    'shift', (select to_jsonb(s) from employee_shifts s
      join employee_profiles e on e.shift_id = s.id
      where e.id = uid and s.is_active),
    'record', (select to_jsonb(r) from attendance_records r
      where r.employee_id = uid and
        (r.attendance_date = today or (r.attendance_date = today - 1 and r.check_in_time > stamp - interval '24 hours' and r.check_out_time is null))
      order by r.attendance_date desc limit 1),
    'corrections', (select coalesce(jsonb_agg(t), '[]'::jsonb) from (
      select requested_date, status, reason from attendance_correction_requests
      where employee_id = uid
      order by created_at desc limit 8) t)
  );
end $$;

-- 3. Replace staff_attendance_punch to support team leader check-in/out on behalf of members
drop function if exists public.staff_attendance_punch(text, double precision, double precision, double precision, uuid);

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
  late boolean;
  d double precision;
  v_anywhere boolean := false;
  v_office_id uuid;
  v_addr text;
  v_leader_name text;
begin
  if access_for(actor_uid) is null then raise exception 'Attendance access unavailable.'; end if;

  if target_uid = actor_uid then
    -- Block independent punch if user belongs to an active team with another assigned leader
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
    -- Only the assigned team leader may punch on behalf of a team member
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
    -- Anywhere check-in: always capture & store GPS coordinates without radius block
    if site.id is not null then
      d := sin(radians(p_lat - site.latitude) / 2)^2
         + cos(radians(site.latitude)) * cos(radians(p_lat)) * sin(radians(p_lng - site.longitude) / 2)^2;
      metres := 12742000 * asin(sqrt(least(1, greatest(0, d))));
    end if;
    v_addr := format('Anywhere (%s, %s)', round(p_lat::numeric, 5), round(p_lng::numeric, 5));
  end if;

  if p_event = 'check_in' then
    if today < emp.joining_date then raise exception 'Attendance has not started yet.'; end if;
    if sh.sunday_off and extract(isodow from today) = 7 then raise exception 'Sunday is a weekly off.'; end if;
    if sh.flexible_start and stamp < ((today + sh.start_time) at time zone 'Asia/Kolkata') then
      raise exception 'Check-in opens at % IST.', to_char(sh.start_time, 'HH24:MI');
    end if;
    late := stamp > ((today + sh.start_time) at time zone 'Asia/Kolkata') + make_interval(mins => sh.grace_period_minutes);
    insert into attendance_records(
      employee_id, attendance_date, office_location_id, shift_id, check_in_time,
      check_in_lat, check_in_lng, check_in_accuracy, check_in_distance_meters, check_in_address,
      is_late, status
    ) values (
      target_uid, today, site.id, sh.id, stamp,
      p_lat, p_lng, p_accuracy, metres, v_addr,
      late, (case when late then 'late' else 'present' end)::attendance_status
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
      overtime_minutes = case when sh.allow_overtime then greatest(0, minutes - round(sh.required_hours * 60)::int) else 0 end,
      is_early_departure = case when sh.flexible_start then minutes < round(sh.required_hours * 60)::int
        else stamp < ((rec.attendance_date + sh.end_time) at time zone 'Asia/Kolkata') end,
      status = case when minutes < sh.required_hours * 30 then 'half_day'::attendance_status else rec.status end,
      updated_at = stamp
      where id = rec.id;
  end if;

  insert into attendance_events(employee_id, attendance_record_id, event_type, event_time, latitude, longitude, accuracy, distance_meters, office_location_id)
    values (target_uid, rec.id, p_event::attendance_event_type, stamp, p_lat, p_lng, p_accuracy, metres, site.id);

  if target_uid <> actor_uid then
    insert into attendance_audit_logs(actor_id, action, entity_type, entity_id, details)
      values (actor_uid, 'leader_' || p_event, 'attendance_record', rec.id,
        jsonb_build_object('target_employee_id', target_uid, 'event', p_event));
  end if;
end $$;

-- 4. Update staff_attendance_teams_list() to expose leader_id & leader_name
create or replace function public.staff_attendance_teams_list()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, staff_attendance as $$
begin
  if access_for(auth.uid()) is distinct from 'admin' then raise exception 'Admin access required.'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id,
      'name', t.name,
      'description', t.description,
      'allow_anywhere', t.allow_anywhere,
      'office_location_id', t.office_location_id,
      'office_name', o.name,
      'leader_id', t.leader_id,
      'leader_name', lp.full_name,
      'is_active', t.is_active,
      'members', coalesce((
        select jsonb_agg(jsonb_build_object(
          'employee_id', m.employee_id,
          'full_name', p.full_name,
          'employee_code', e.employee_code,
          'check_in_mode', m.check_in_mode,
          'office_location_id', m.office_location_id,
          'office_name', mo.name
        ) order by p.full_name)
        from attendance_team_members m
        join public.profiles p on p.id = m.employee_id
        left join employee_profiles e on e.id = m.employee_id
        left join office_locations mo on mo.id = m.office_location_id
        where m.team_id = t.id
      ), '[]'::jsonb)
    ) order by t.name)
    from attendance_teams t
    left join office_locations o on o.id = t.office_location_id
    left join public.profiles lp on lp.id = t.leader_id
    where t.is_active
  ), '[]'::jsonb);
end $$;

-- 5. Update staff_attendance_team_save() to persist optional leader_id
create or replace function public.staff_attendance_team_save(p_data jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog, staff_attendance as $$
declare
  v_id uuid;
  v_leader_id uuid;
  v_member jsonb;
  v_members jsonb := coalesce(p_data->'members', '[]'::jsonb);
begin
  if access_for(auth.uid()) is distinct from 'admin' then raise exception 'Admin access required.'; end if;
  if coalesce(trim(p_data->>'name'), '') = '' then raise exception 'Team name is required.'; end if;

  v_leader_id := nullif(p_data->>'leader_id', '')::uuid;
  if v_leader_id is not null and access_for(v_leader_id) is null then
    raise exception 'Select an active staff member as team leader.';
  end if;

  v_id := nullif(p_data->>'id', '')::uuid;
  if v_id is null then
    insert into attendance_teams(name, description, allow_anywhere, office_location_id, leader_id, is_active)
    values (
      trim(p_data->>'name'),
      nullif(trim(coalesce(p_data->>'description', '')), ''),
      coalesce((p_data->>'allow_anywhere')::boolean, false),
      nullif(p_data->>'office_location_id', '')::uuid,
      v_leader_id,
      true
    ) returning id into v_id;
  else
    update attendance_teams set
      name = trim(p_data->>'name'),
      description = nullif(trim(coalesce(p_data->>'description', '')), ''),
      allow_anywhere = coalesce((p_data->>'allow_anywhere')::boolean, false),
      office_location_id = nullif(p_data->>'office_location_id', '')::uuid,
      leader_id = v_leader_id,
      updated_at = now()
    where id = v_id;
  end if;

  delete from attendance_team_members where team_id = v_id;
  for v_member in select * from jsonb_array_elements(v_members)
  loop
    insert into attendance_team_members(team_id, employee_id, check_in_mode, office_location_id)
    values (
      v_id,
      (v_member->>'employee_id')::uuid,
      coalesce(nullif(v_member->>'check_in_mode', ''), 'team'),
      nullif(v_member->>'office_location_id', '')::uuid
    )
    on conflict (team_id, employee_id) do update set
      check_in_mode = excluded.check_in_mode,
      office_location_id = excluded.office_location_id;
  end loop;

  return jsonb_build_object('id', v_id);
end $$;

revoke all on function public.staff_attendance_punch(text, double precision, double precision, double precision, uuid, uuid) from public, anon;
grant execute on function public.staff_attendance_punch(text, double precision, double precision, double precision, uuid, uuid) to authenticated;

commit;
