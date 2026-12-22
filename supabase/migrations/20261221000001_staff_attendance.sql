-- Staff attendance v1. No app profile changes, backfills or sample locations.
-- The private schema is intentionally separate from the prototype public tables.
begin;
create schema if not exists staff_attendance;
revoke all on schema staff_attendance from public, anon, authenticated;
set local search_path = staff_attendance, pg_catalog;

DO $$ BEGIN
  CREATE TYPE attendance_status AS ENUM ('present', 'late', 'half_day', 'absent', 'on_leave', 'holiday', 'weekly_off');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
  CREATE TYPE attendance_event_type AS ENUM ('check_in', 'check_out', 'break_start', 'break_end');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
  CREATE TYPE correction_status AS ENUM ('pending', 'approved', 'rejected');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
  CREATE TYPE attendance_role AS ENUM ('admin', 'manager', 'employee');
EXCEPTION
  WHEN duplicate_object THEN null;
END $$;

-- ============================================================================
-- 2. TABLES
-- ============================================================================

-- A. Departments
CREATE TABLE IF NOT EXISTS departments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  code TEXT NOT NULL UNIQUE,
  description TEXT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- B. Office Locations & Geofence
CREATE TABLE IF NOT EXISTS office_locations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  address TEXT NOT NULL,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  geofence_radius_meters INTEGER NOT NULL DEFAULT 150,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- C. Shifts
CREATE TABLE IF NOT EXISTS employee_shifts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  start_time TIME NOT NULL DEFAULT '09:00:00',
  end_time TIME NOT NULL DEFAULT '18:00:00',
  break_duration_minutes INTEGER NOT NULL DEFAULT 60,
  grace_period_minutes INTEGER NOT NULL DEFAULT 15,
  required_hours NUMERIC(4,2) NOT NULL DEFAULT 8.00,
  allow_overtime BOOLEAN NOT NULL DEFAULT true,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Fixed shifts keep their existing hours. A flexible shift starts at the punch
-- and ends after the required working minutes, excluding recorded breaks.
alter table employee_shifts add column if not exists flexible_start boolean not null default false;
alter table employee_shifts add column if not exists sunday_off boolean not null default false;

-- D. Identity is validated against active public.profiles in access_for.
-- Keep foreign keys private so enrollment cannot block the app's profile lifecycle.
CREATE TABLE IF NOT EXISTS employee_profiles (
  id UUID PRIMARY KEY,
  employee_code TEXT UNIQUE,
  designation TEXT,
  department_id UUID REFERENCES departments(id),
  reporting_manager_id UUID,
  attendance_role attendance_role NOT NULL DEFAULT 'employee',
  office_location_id UUID REFERENCES office_locations(id),
  shift_id UUID REFERENCES employee_shifts(id),
  is_active BOOLEAN NOT NULL DEFAULT true,
  joining_date DATE NOT NULL DEFAULT (now() at time zone 'Asia/Kolkata')::date,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

alter table employee_profiles add column if not exists attendance_optional boolean not null default false;

-- E. Manager Assignments (Manager to Employee oversight)
CREATE TABLE IF NOT EXISTS manager_assignments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  manager_id UUID NOT NULL,
  employee_id UUID NOT NULL REFERENCES employee_profiles(id),
  department_id UUID REFERENCES departments(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(manager_id, employee_id)
);

-- F. Attendance Records (Daily consolidated log per employee)
CREATE TABLE IF NOT EXISTS attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  employee_id UUID NOT NULL REFERENCES employee_profiles(id),
  attendance_date DATE NOT NULL,
  shift_id UUID REFERENCES employee_shifts(id),
  office_location_id UUID REFERENCES office_locations(id),
  check_in_time TIMESTAMPTZ,
  check_out_time TIMESTAMPTZ,
  check_in_lat DOUBLE PRECISION,
  check_in_lng DOUBLE PRECISION,
  check_out_lat DOUBLE PRECISION,
  check_out_lng DOUBLE PRECISION,
  check_in_accuracy DOUBLE PRECISION,
  check_out_accuracy DOUBLE PRECISION,
  check_in_distance_meters DOUBLE PRECISION,
  check_out_distance_meters DOUBLE PRECISION,
  total_working_minutes INTEGER NOT NULL DEFAULT 0,
  overtime_minutes INTEGER NOT NULL DEFAULT 0,
  status attendance_status NOT NULL DEFAULT 'present',
  is_late BOOLEAN NOT NULL DEFAULT false,
  is_early_departure BOOLEAN NOT NULL DEFAULT false,
  check_in_address TEXT,
  check_out_address TEXT,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(employee_id, attendance_date)
);

-- G. Attendance Events (Immutable audit log of all events)
CREATE TABLE IF NOT EXISTS attendance_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  attendance_record_id UUID REFERENCES attendance_records(id),
  employee_id UUID NOT NULL REFERENCES employee_profiles(id),
  event_type attendance_event_type NOT NULL,
  event_time TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  accuracy DOUBLE PRECISION,
  distance_meters DOUBLE PRECISION,
  office_location_id UUID REFERENCES office_locations(id),
  device_info TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- H. Attendance Settings
CREATE TABLE IF NOT EXISTS attendance_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  grace_period_minutes INTEGER NOT NULL DEFAULT 15,
  half_day_threshold_hours NUMERIC(4,2) NOT NULL DEFAULT 4.5,
  full_day_threshold_hours NUMERIC(4,2) NOT NULL DEFAULT 8.0,
  max_gps_accuracy_meters INTEGER NOT NULL DEFAULT 150,
  require_geofence_for_checkout BOOLEAN NOT NULL DEFAULT false,
  allow_correction_requests BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- I. Attendance Correction Requests
CREATE TABLE IF NOT EXISTS attendance_correction_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  attendance_record_id UUID REFERENCES attendance_records(id),
  employee_id UUID NOT NULL REFERENCES employee_profiles(id),
  requested_date DATE NOT NULL,
  requested_check_in TIMESTAMPTZ,
  requested_check_out TIMESTAMPTZ,
  reason TEXT NOT NULL,
  status correction_status NOT NULL DEFAULT 'pending',
  reviewed_by UUID,
  reviewed_at TIMESTAMPTZ,
  reviewer_comment TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- J. Attendance Audit Logs
CREATE TABLE IF NOT EXISTS attendance_audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id UUID NOT NULL,
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id UUID,
  details JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- K. Company Holidays
CREATE TABLE IF NOT EXISTS holidays (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  date DATE NOT NULL,
  description TEXT,
  is_optional BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 3. INDEXES
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_attendance_records_emp_date ON attendance_records(employee_id, attendance_date);
CREATE INDEX IF NOT EXISTS idx_attendance_records_status ON attendance_records(status);
CREATE INDEX IF NOT EXISTS idx_attendance_records_date ON attendance_records(attendance_date);
CREATE INDEX IF NOT EXISTS idx_attendance_events_rec_id ON attendance_events(attendance_record_id);
CREATE INDEX IF NOT EXISTS idx_attendance_events_emp_time ON attendance_events(employee_id, event_time);
CREATE INDEX IF NOT EXISTS idx_manager_assignments_mgr ON manager_assignments(manager_id);
CREATE INDEX IF NOT EXISTS idx_manager_assignments_emp ON manager_assignments(employee_id);
CREATE INDEX IF NOT EXISTS idx_employee_profiles_dept ON employee_profiles(department_id);
CREATE INDEX IF NOT EXISTS idx_correction_requests_emp ON attendance_correction_requests(employee_id);
CREATE INDEX IF NOT EXISTS idx_correction_requests_status ON attendance_correction_requests(status);

-- ============================================================================

alter table attendance_records add column if not exists break_started_at timestamptz;
alter table attendance_records add column if not exists break_seconds integer not null default 0;
alter table attendance_correction_requests add column if not exists original_updated_at timestamptz;
create unique index if not exists one_pending_correction on attendance_correction_requests(employee_id,requested_date) where status = 'pending';
revoke all on all tables in schema staff_attendance from public, anon, authenticated;
do $$ declare t record;
begin
  for t in select tablename from pg_catalog.pg_tables where schemaname = 'staff_attendance' loop
    execute format('alter table staff_attendance.%I enable row level security', t.tablename);
  end loop;
end $$;

-- All data access goes through authenticated functions using the caller's ID.
create or replace function staff_attendance.access_for(uid uuid)
returns text language sql stable security definer set search_path = pg_catalog,staff_attendance as $$
  select case
    when p.role::text in ('admin','super_admin') or 'admin'=any(p.roles) or 'super_admin'=any(p.roles) then 'admin'
    when p.role::text='manager' or 'manager'=any(p.roles) or e.attendance_role='manager' then 'manager'
    else 'employee' end
  from public.profiles p left join employee_profiles e on e.id=p.id
  where p.id=uid and p.is_active and p.deleted_at is null and p.role::text <> 'customer'
    and not coalesce('customer'=any(p.roles),false)
    and coalesce(e.is_active,true)
    and not exists (select 1 from public.user_permissions u where u.user_id=p.id
      and u.permission_key='attendance.view' and not u.is_allowed);
$$;

create or replace function staff_attendance.can_review(uid uuid, target uuid)
returns boolean language sql stable security definer set search_path = pg_catalog,staff_attendance as $$
  select uid <> target and case access_for(uid)
    when 'admin' then true
    when 'manager' then exists(select 1 from employee_profiles where id=target and reporting_manager_id=uid)
      or exists(select 1 from manager_assignments where manager_id=uid and employee_id=target)
    else false end;
$$;

create or replace function public.staff_attendance_home()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog,staff_attendance as $$
declare
  uid uuid := auth.uid();
  level_name text := access_for(uid);
  today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if level_name is null then raise exception 'Attendance access unavailable.'; end if;
  return jsonb_build_object(
    'day', today, 'now', now(), 'role', level_name,
    'employee', (select coalesce(to_jsonb(e),'{}'::jsonb) || jsonb_build_object(
        'id',p.id, 'full_name',p.full_name,'attendance_role',level_name,
        'employee_code',coalesce(e.employee_code,'Unassigned'), 'department_name',d.name,
        'manager_name',(select m.full_name from public.profiles m where m.id=e.reporting_manager_id))
      from public.profiles p left join employee_profiles e on p.id=e.id
      left join departments d on d.id=e.department_id where p.id=uid),
    'office',(select to_jsonb(o) from office_locations o join employee_profiles e
      on e.office_location_id=o.id where e.id=uid and o.is_active),
    'shift',(select to_jsonb(s) from employee_shifts s join employee_profiles e
      on e.shift_id=s.id where e.id=uid and s.is_active),
    'record',(select to_jsonb(r) from attendance_records r where employee_id=uid and
      (attendance_date=today or (attendance_date=today-1 and check_in_time>now()-interval '24 hours' and check_out_time is null))
      order by attendance_date desc limit 1),
    'corrections',(select coalesce(jsonb_agg(t),'[]') from (
      select requested_date, status, reason from attendance_correction_requests where employee_id=uid
      order by created_at desc limit 8) t)
  );
end $$;

-- The browser supplies a location only. Date, employee, office and times come from the server.
create or replace function public.staff_attendance_punch(
  p_event text, p_lat double precision, p_lng double precision, p_accuracy double precision, p_record uuid default null)
returns void language plpgsql security definer set search_path = pg_catalog,staff_attendance as $$
declare
  uid uuid := auth.uid(); stamp timestamptz := now();
  today date := (stamp at time zone 'Asia/Kolkata')::date;
  emp employee_profiles; site office_locations; sh employee_shifts; rec attendance_records;
  metres double precision; minutes integer; late boolean; d double precision;
begin
  if access_for(uid) is null then raise exception 'Attendance access unavailable.'; end if;
  select * into emp from employee_profiles where id=uid and is_active for update;
  if not found then raise exception 'Ask the administrator to assign your office and shift.'; end if;
  if p_event is null or p_event not in ('check_in','check_out','break_start','break_end') then raise exception 'Invalid action.'; end if;
  if p_lat is null or p_lng is null or p_accuracy is null or p_lat not between -90 and 90
      or p_lng not between -180 and 180 or not(p_accuracy>0 and p_accuracy<=150) then
    raise exception 'A more precise location is required. Enable precise GPS and retry.';
  end if;
  select * into rec from attendance_records where employee_id=uid and
    (attendance_date=today or (attendance_date=today-1 and check_in_time>stamp-interval '24 hours' and check_out_time is null))
    order by attendance_date desc limit 1 for update;
  if p_event='check_in' then
    if rec.id is not null then raise exception 'Attendance already recorded. Refresh to see today’s status.'; end if;
  elsif rec.id is null or rec.id is distinct from p_record or rec.check_out_time is not null or rec.check_in_time is null then
    raise exception 'No matching open shift. Refresh attendance.';
  end if;
  select * into site from office_locations where id=coalesce(rec.office_location_id,emp.office_location_id) and is_active;
  select * into sh from employee_shifts where id=coalesce(rec.shift_id,emp.shift_id) and is_active;
  if site.id is null or sh.id is null then raise exception 'An active office and shift are required.'; end if;
  d := sin(radians(p_lat-site.latitude)/2)^2 + cos(radians(site.latitude))*cos(radians(p_lat))*sin(radians(p_lng-site.longitude)/2)^2;
  metres := 12742000 * asin(sqrt(least(1,greatest(0,d))));
  if p_accuracy>site.geofence_radius_meters then raise exception 'Location accuracy is too low for this office.'; end if;
  if metres>site.geofence_radius_meters then raise exception 'Outside the assigned office radius (% m).',site.geofence_radius_meters; end if;

  if p_event='check_in' then
    if today < emp.joining_date then raise exception 'Attendance has not started yet.'; end if;
    if sh.sunday_off and extract(isodow from today)=7 then raise exception 'Sunday is a weekly off.'; end if;
    if sh.flexible_start and stamp < ((today+sh.start_time) at time zone 'Asia/Kolkata') then
      raise exception 'Check-in opens at % IST.',to_char(sh.start_time,'HH24:MI');
    end if;
    late := stamp > ((today+sh.start_time) at time zone 'Asia/Kolkata')+make_interval(mins=>sh.grace_period_minutes);
    insert into attendance_records(employee_id,attendance_date,office_location_id,shift_id,check_in_time,
        check_in_lat,check_in_lng,check_in_accuracy,check_in_distance_meters,check_in_address,is_late,status)
      values(uid,today,site.id,sh.id,stamp,p_lat,p_lng,p_accuracy,metres,site.address,late,
        (case when late then 'late' else 'present' end)::attendance_status)
      returning * into rec;
  elsif p_event='break_start' then
    if rec.break_started_at is not null then raise exception 'Break already started.'; end if;
    update attendance_records set break_started_at=stamp,updated_at=stamp where id=rec.id;
  elsif p_event='break_end' then
    if rec.break_started_at is null then raise exception 'No active break.'; end if;
    update attendance_records set break_seconds=break_seconds+greatest(0,floor(extract(epoch from stamp-break_started_at))::int),
      break_started_at=null,updated_at=stamp where id=rec.id;
  else
    if rec.break_started_at is not null then raise exception 'End your break before checking out.'; end if;
    minutes := greatest(0,floor((extract(epoch from stamp-rec.check_in_time)-rec.break_seconds)/60)::int);
    update attendance_records set check_out_time=stamp,check_out_lat=p_lat,check_out_lng=p_lng,
      check_out_distance_meters=metres,check_out_accuracy=p_accuracy,check_out_address=site.address,
      total_working_minutes=minutes,overtime_minutes=case when sh.allow_overtime then greatest(0,minutes-round(sh.required_hours*60)::int) else 0 end,
      is_early_departure=case when sh.flexible_start then minutes < round(sh.required_hours*60)::int
        else stamp < ((rec.attendance_date+sh.end_time) at time zone 'Asia/Kolkata') end,
      status=case when minutes < sh.required_hours*30 then 'half_day'::attendance_status else rec.status end,
      updated_at=stamp where id=rec.id;
  end if;
  insert into attendance_events(employee_id,attendance_record_id,event_type,event_time,latitude,longitude,accuracy,distance_meters,office_location_id)
    values(uid,rec.id,p_event::attendance_event_type,stamp,p_lat,p_lng,p_accuracy,metres,site.id);
end $$;

create or replace function public.staff_attendance_list(p_from date, p_to date, p_team boolean default false)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog,staff_attendance as $$
declare uid uuid := auth.uid(); level_name text:=access_for(uid); result jsonb;
begin
  if level_name is null or (p_team and level_name not in ('admin','manager')) then raise exception 'Attendance access unavailable.'; end if;
  if p_from is null or p_to is null or p_to-p_from not between 0 and 31 then raise exception 'Select up to one month.'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'employee_id',r.employee_id,'attendance_date',r.attendance_date,
    'check_in_time',r.check_in_time,'check_out_time',r.check_out_time,'status',r.status,
    'total_working_minutes',r.total_working_minutes,'overtime_minutes',r.overtime_minutes,
    'is_late',r.is_late,'is_early_departure',r.is_early_departure,'break_seconds',r.break_seconds,
    'office_locations',jsonb_build_object('name',o.name),
    'employee_profiles',jsonb_build_object('employee_code',e.employee_code,'profiles',jsonb_build_object('full_name',p.full_name)))
    order by r.attendance_date desc, p.full_name), '[]') into result
  from attendance_records r join public.profiles p on p.id=r.employee_id
  join employee_profiles e on e.id=r.employee_id left join office_locations o on r.office_location_id=o.id
  where r.attendance_date between p_from and p_to
    and (case when p_team then level_name='admin' or e.reporting_manager_id=uid or
      exists(select 1 from manager_assignments a where a.manager_id=uid and a.employee_id=r.employee_id)
      else r.employee_id=uid end);
  return result;
end $$;

create or replace function public.staff_attendance_setup()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog,staff_attendance as $$
begin
  if access_for(auth.uid()) is distinct from 'admin' then raise exception 'Admin access required.'; end if;
  return jsonb_build_object(
    'offices',coalesce((select jsonb_agg(o order by name) from office_locations o where is_active),'[]'),
    'shifts',coalesce((select jsonb_agg(s order by name) from employee_shifts s where is_active),'[]'),
    'staff',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'full_name',p.full_name,
      'role',access_for(p.id),'office_id',e.office_location_id,'shift_id',e.shift_id,
      'manager_id',e.reporting_manager_id,'code',e.employee_code,'updated_at',e.updated_at,
      'attendance_optional',coalesce(e.attendance_optional,false))
      order by p.full_name,p.id) from public.profiles p left join employee_profiles e on e.id=p.id
      where p.is_active and p.role::text<>'customer' and access_for(p.id) is not null),'[]'));
end $$;

create or replace function public.staff_attendance_configure(p_action text,p_data jsonb)
returns uuid language plpgsql security definer set search_path = pg_catalog,staff_attendance as $$
declare
  uid uuid := auth.uid(); target uuid; mgr uuid; location uuid; shift uuid;
  title text:=trim(p_data->>'name'); lat double precision; lng double precision;
  radius integer; starts time; ends time; grace integer; hours numeric; prior employee_profiles;
begin
  if access_for(uid) is distinct from 'admin' then raise exception 'Admin access required.'; end if;
  if p_action in ('office','shift') and coalesce(title,'')='' then raise exception 'Name required.'; end if;
  if p_action='office' then
    lat:=(p_data->>'lat')::double precision; lng:=(p_data->>'lng')::double precision;
    radius:=(p_data->>'radius')::integer;
    if lat is null or lng is null or radius is null or lat not between -90 and 90 or lng not between -180 and 180
      or radius not between 10 and 5000 or coalesce(trim(p_data->>'address'),'')='' then raise exception 'Invalid office details.'; end if;
    perform pg_advisory_xact_lock(hashtext('att.office.'||lower(title)));
    if exists(select 1 from office_locations where lower(name)=lower(title)) then raise exception 'Office name already in use.'; end if;
    insert into office_locations(name,address,latitude,longitude,geofence_radius_meters)
      values(title,trim(p_data->>'address'),lat,lng,radius) returning id into target;
  elsif p_action='shift' then
    starts:=(p_data->>'start')::time; ends:=(p_data->>'end')::time;
    grace:=(p_data->>'grace')::integer; hours:=(p_data->>'hours')::numeric;
    if starts is null or ends is null or grace is null or hours is null or starts>=ends
      or grace not between 0 and 120 or hours<=0 or hours>extract(epoch from ends-starts)/3600
      or (coalesce((p_data->>'flexible_start')::boolean,false) and
        extract(epoch from starts)+grace*60+hours*3600>=86400)
      then raise exception 'Check shift hours and grace period.'; end if;
    perform pg_advisory_xact_lock(hashtext('att.shift.'||lower(title)));
    if exists(select 1 from employee_shifts where lower(name)=lower(title)) then raise exception 'Shift name already in use.'; end if;
    insert into employee_shifts(name,start_time,end_time,grace_period_minutes,required_hours,break_duration_minutes,
        flexible_start,sunday_off)
      values(title,starts,ends,grace,hours,0,coalesce((p_data->>'flexible_start')::boolean,false),
        coalesce((p_data->>'sunday_off')::boolean,false)) returning id into target;
  elsif p_action='assign' then
    target:=(p_data->>'id')::uuid; mgr:=(p_data->>'manager_id')::uuid;
    location:=(p_data->>'office_id')::uuid; shift:=(p_data->>'shift_id')::uuid;
    if access_for(target) is null or not exists(select 1 from office_locations where id=location and is_active)
      or not exists(select 1 from employee_shifts where id=shift and is_active) then raise exception 'Select active staff, office and shift.'; end if;
    if mgr is not null and (mgr=target or coalesce(access_for(mgr),'') not in ('manager','admin')) then raise exception 'Invalid manager.'; end if;
    perform pg_advisory_xact_lock(hashtext('att.staff.'||target::text));
    select * into prior from employee_profiles where id=target for update;
    if prior.updated_at is distinct from (p_data->>'updated_at')::timestamptz then raise exception 'Assignment changed. Refresh and retry.'; end if;
    if exists(select 1 from attendance_records where employee_id=target and check_in_time>now()-interval '24 hours' and check_out_time is null)
      then raise exception 'Wait until the current shift is closed.'; end if;
    insert into employee_profiles(id,employee_code,office_location_id,shift_id,reporting_manager_id,attendance_optional)
      values(target,'EMP-'||upper(left(target::text,8)),location,shift,mgr,
        coalesce((p_data->>'attendance_optional')::boolean,prior.attendance_optional,false))
      on conflict(id) do update set office_location_id=excluded.office_location_id,shift_id=excluded.shift_id,
        reporting_manager_id=excluded.reporting_manager_id,attendance_optional=excluded.attendance_optional,updated_at=now();
  else raise exception 'Unknown setup action.'; end if;
  insert into attendance_audit_logs(actor_id,action,entity_type,entity_id,details)
    values(uid,p_action,'setup',target,jsonb_build_object('previous',to_jsonb(prior),'input',p_data));
  return target;
end $$;

create or replace function public.staff_attendance_requests()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog,staff_attendance as $$
begin
  if coalesce(access_for(auth.uid()),'') not in ('admin','manager') then raise exception 'Manager access required.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',p.full_name,'date',c.requested_date,
    'reason',c.reason,'start',c.requested_check_in,'end',c.requested_check_out,
    'original_start',r.check_in_time,'original_end',r.check_out_time) order by c.created_at)
    from attendance_correction_requests c join public.profiles p on p.id=c.employee_id
    left join attendance_records r on r.id=c.attendance_record_id
    where c.status='pending' and can_review(auth.uid(),c.employee_id)),'[]');
end $$;

create or replace function public.staff_attendance_request(p_date date, p_in time, p_out time, p_reason text)
returns void language plpgsql security definer set search_path = pg_catalog,staff_attendance as $$
declare uid uuid := auth.uid(); rec attendance_records; emp employee_profiles;
begin
  select * into emp from employee_profiles where id=uid for update;
  if access_for(uid) is null or emp.shift_id is null then raise exception 'Active shift required.'; end if;
  if p_date is null or p_date<emp.joining_date or p_in is null or p_out is null or p_out<=p_in or
    ((p_date+p_out) at time zone 'Asia/Kolkata')>now() or length(coalesce(trim(p_reason),'')) not between 3 and 500
    then raise exception 'Enter a valid completed shift and a reason.'; end if;
  select * into rec from attendance_records where employee_id=uid and attendance_date=p_date for update;
  if rec.check_in_time is not null and rec.check_out_time is null and rec.check_in_time>now()-interval '24 hours' then
    raise exception 'Close the current shift before requesting a correction.';
  end if;
  if extract(isodow from p_date)=7 and exists (
    select 1 from employee_shifts where id=coalesce(rec.shift_id,emp.shift_id) and sunday_off
  ) then raise exception 'Sunday is a weekly off.'; end if;
  if rec.status in ('holiday','weekly_off','on_leave') or coalesce(rec.break_seconds,0)>=extract(epoch from p_out-p_in)
    then raise exception 'Check the day and recorded breaks.'; end if;
  insert into attendance_correction_requests(attendance_record_id,employee_id,requested_date,requested_check_in,requested_check_out,reason,original_updated_at)
    values(rec.id,uid,p_date,(p_date+p_in) at time zone 'Asia/Kolkata',(p_date+p_out) at time zone 'Asia/Kolkata',trim(p_reason),rec.updated_at);
exception when unique_violation then raise exception 'A request is already pending for this day.';
end $$;

create or replace function public.staff_attendance_review(p_id uuid, p_approve boolean)
returns void language plpgsql security definer set search_path = pg_catalog,staff_attendance as $$
declare uid uuid:=auth.uid(); c attendance_correction_requests; emp employee_profiles; old attendance_records;
  sh employee_shifts; minutes integer; late boolean; rec_id uuid;
begin
  select * into c from attendance_correction_requests where id=p_id and status='pending' for update;
  if c.id is null or p_approve is null or can_review(uid,c.employee_id) is not true then raise exception 'Request unavailable.'; end if;
  if p_approve then
    select * into emp from employee_profiles where id=c.employee_id and is_active for update;
    select * into old from attendance_records where employee_id=c.employee_id and attendance_date=c.requested_date for update;
    if emp.id is null or old.id is distinct from c.attendance_record_id or old.updated_at is distinct from c.original_updated_at then
      raise exception 'The original record changed. Reject and request a fresh correction.';
    end if;
    select * into strict sh from employee_shifts where id=coalesce(old.shift_id,emp.shift_id);
    if sh.sunday_off and extract(isodow from c.requested_date)=7 then raise exception 'Sunday is a weekly off.'; end if;
    minutes:=floor((extract(epoch from c.requested_check_out-c.requested_check_in)-coalesce(old.break_seconds,0))/60)::int;
    late:= c.requested_check_in > ((c.requested_date+sh.start_time) at time zone 'Asia/Kolkata')+make_interval(mins=>sh.grace_period_minutes);
    insert into attendance_records(employee_id,attendance_date,shift_id,office_location_id,check_in_time,check_out_time,
        total_working_minutes,overtime_minutes,is_late,is_early_departure,status,notes)
      values(emp.id,c.requested_date,sh.id,coalesce(old.office_location_id,emp.office_location_id),c.requested_check_in,c.requested_check_out,
        minutes,case when sh.allow_overtime then greatest(0,minutes-round(sh.required_hours*60)::int) else 0 end,
        late,case when sh.flexible_start then minutes < round(sh.required_hours*60)::int
          else c.requested_check_out<((c.requested_date+sh.end_time) at time zone 'Asia/Kolkata') end,
        (case when minutes<sh.required_hours*30 then 'half_day' when late then 'late' else 'present' end)::attendance_status,'Approved correction')
      on conflict(employee_id,attendance_date) do update set check_in_time=excluded.check_in_time,check_out_time=excluded.check_out_time,
        total_working_minutes=excluded.total_working_minutes,overtime_minutes=excluded.overtime_minutes,is_late=excluded.is_late,
        is_early_departure=excluded.is_early_departure,status=excluded.status,break_started_at=null,updated_at=now() returning id into rec_id;
  end if;
  update attendance_correction_requests set status=(case when p_approve then 'approved' else 'rejected' end)::correction_status,
    reviewed_by=uid,reviewed_at=now(),updated_at=now(),attendance_record_id=coalesce(rec_id,attendance_record_id) where id=c.id;
  insert into attendance_audit_logs(actor_id,action,entity_type,entity_id,details)
    values(uid,case when p_approve then 'approve' else 'reject' end,'correction',c.id,
      jsonb_build_object('original',to_jsonb(old),'request',to_jsonb(c)));
end $$;

revoke all on all functions in schema staff_attendance from public, anon, authenticated;
do $$ declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on p.pronamespace=n.oid
    where n.nspname='public' and p.proname in ('staff_attendance_home','staff_attendance_punch','staff_attendance_list',
       'staff_attendance_setup','staff_attendance_configure','staff_attendance_requests','staff_attendance_request','staff_attendance_review')
  loop
    execute format('revoke all on function %s from public, anon',f);
    execute format('grant execute on function %s to authenticated',f);
  end loop;
end $$;
commit;
