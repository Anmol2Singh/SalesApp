// Run with Node and @electric-sql/pglite. Only an in-memory database is used.
import { createFixture, ids } from './fixture.mjs';
import assert from 'node:assert/strict';
const { db, sql, run, asUser } = await createFixture(process.argv[2]);
const [admin,manager,staff,other,customer,disabled]=ids;
const invoke = async (name, ...params) => (await run('select public.staff_attendance_'+name+'('+params.map((_, i)=>'$'+(i+1)).join(',')+') as response',params)).response;
const configure = (action,data)=>invoke('configure',action,JSON.stringify(data));
const punch = (event,id=null,lat=18.52,accuracy=8)=>invoke('punch',event,lat,73.85,accuracy,id);
try {
assert.equal((await run(`select count(*)::int as n from pg_constraint
  where connamespace='staff_attendance'::regnamespace and contype='f'
    and confrelid in (select oid from pg_class where relnamespace='public'::regnamespace)`)).n,0);
await db.exec('set role anon');
await assert.rejects(invoke('home'), /permission denied/);
await db.exec('set role authenticated');
await asUser(customer); await assert.rejects(invoke('home'), /unavailable/);
await asUser(disabled); await assert.rejects(invoke('home'), /unavailable/);
await asUser(staff); await assert.rejects(punch('check_in'),/assign your office/);
await asUser(admin);
assert.equal((await invoke('setup')).staff.length,4);
const office_id=await configure('office',{name:'Office',address:'Test',lat:18.52,lng:73.85,radius:150});
const shift_id=await configure('shift',{name:'Day',start:'09:00',end:'18:00',hours:8,grace:15});
await assert.rejects(configure('office',{name:'office',address:'Test',lat:18.52,lng:73.85,radius:150}), /already in use/);
await assert.rejects(configure('shift',{name:'Invalid',start:'10:00',end:'17:00',hours:8,grace:15}), /shift hours/);
await configure('assign',{id:staff,office_id,shift_id,manager_id:manager});
await configure('assign',{id:other,office_id,shift_id});
await assert.rejects(configure('assign',{id:other,office_id,shift_id}),/changed/);
await asUser(staff);
await assert.rejects(invoke('setup'),/Admin/);
await assert.rejects(punch('check_in',null,18.7),/Outside/);
await assert.rejects(punch('check_in',null,18.52,200),/precise/);
await assert.rejects(punch('check_out'),/open shift/);
await punch('check_in');
const home=await invoke('home');
assert.equal(home.employee.id,staff);
assert.equal(home.office.id,office_id);
assert.equal(home.shift.id,shift_id);
assert.equal(home.employee.reporting_manager_id,manager);
const rid=home.record.id;
await asUser(admin);
const account=(await invoke('setup')).staff.find(u=>u.id===staff);
await assert.rejects(configure('assign',account),/current shift is closed/);
await asUser(staff);
await assert.rejects(punch('check_in'),/already/);
await punch('break_start',rid);
await assert.rejects(punch('check_out',rid),/break/);
// Backdate the synthetic shift and break in one transaction so now() is fixed.
await db.exec('begin; reset role');
await run(`update staff_attendance.attendance_records
  set check_in_time=now()-interval '9 hours 30 minutes',break_started_at=now()-interval '30 minutes'
  where id=$1`,[rid]);
await db.exec('set role authenticated');
await punch('break_end',rid);
await punch('check_out',rid);
const finished=(await invoke('home')).record;
assert.equal(finished.break_seconds,1800);
assert.equal(finished.total_working_minutes,540);
assert.equal(finished.overtime_minutes,60);
await db.exec('commit');
await assert.rejects(punch('check_out',rid),/open shift/);
await assert.rejects(invoke('list',home.day,home.day,true),/unavailable/);
await asUser(other); await punch('check_in');
await asUser(manager);
const team=await invoke('list',home.day,home.day,true);
assert.equal(team.length,1); assert.equal(team[0].employee_id,staff);
await asUser(admin); assert.equal((await invoke('list',home.day,home.day,true)).length,2);
await db.exec("reset role; update staff_attendance.employee_profiles set joining_date=current_date-3; set role authenticated");
const yesterday=(await run("select ($1::date-1)::text as day",[home.day])).day;
await asUser(staff);
await invoke('request',yesterday,'09:16','18:16','Missed punch');
await assert.rejects(invoke('request',yesterday,'09:16','18:16','Missed punch'),/pending/);
await asUser(manager);
const request=(await invoke('requests'))[0];
await asUser(staff); await assert.rejects(invoke('review',request.id,true),/unavailable/);
await asUser(manager); await invoke('review',request.id,true);
await assert.rejects(invoke('review',request.id,true),/unavailable/);
await asUser(staff);
const corrected=(await invoke('list',yesterday,yesterday,false))[0];
assert.equal(corrected.total_working_minutes,540);
assert.equal(corrected.overtime_minutes,60);
assert.equal(corrected.status,'late');
// A newer revision must survive both an outdated approval and a rejection.
await invoke('request',yesterday,'09:00','17:00','Incorrect time');
await asUser(manager);
const stale=(await invoke('requests'))[0];
await db.exec('reset role');
await run("update staff_attendance.attendance_records set updated_at=updated_at+interval '1 second' where id=$1",[corrected.id]);
await db.exec('set role authenticated');
await assert.rejects(invoke('review',stale.id,true),/record changed/);
await invoke('review',stale.id,false);
assert.equal((await invoke('list',yesterday,yesterday,true))[0].total_working_minutes,540);
// Simulate an employee who forgot to end a break and missed the 24-hour checkout window.
await asUser(other);
const open=(await invoke('home')).record;
await punch('break_start',open.id);
await db.exec('reset role');
await run(`update staff_attendance.attendance_records set attendance_date=attendance_date-2,
  check_in_time=check_in_time-interval '2 days',break_started_at=break_started_at-interval '2 days'
  where id=$1`,[open.id]);
await db.exec('set role authenticated');
const expired=(await run("select ($1::date-2)::text as day",[home.day])).day;
await invoke('request',expired,'09:00','17:00','Missed checkout');
await asUser(admin);
const missed=(await invoke('requests'))[0];
await invoke('review',missed.id,true);
await db.exec('reset role');
const closed=await run('select break_started_at,total_working_minutes from staff_attendance.attendance_records where id=$1',[open.id]);
assert.equal(closed.break_started_at,null);
assert.equal(closed.total_working_minutes,480);
assert.equal((await run("select count(*)::int as n from staff_attendance.attendance_audit_logs where details->'original'->>'break_started_at' is not null")).n,1);
await db.exec('set role authenticated');
await asUser(staff);
await db.exec('reset role');
assert.equal((await run('select count(*)::int as n from staff_attendance.attendance_events')).n,6);
await db.exec(sql);
assert.equal((await run('select count(*)::int as n from staff_attendance.attendance_records')).n,3);
assert.deepEqual((await db.query('select * from public.attendance_records')).rows,[{id:1,notes:'Prototype record'}]);
for (const table of ['office_locations','employee_shifts','employee_profiles','attendance_events']) {
  assert.equal((await run('select count(*)::int as n from public.'+table)).n,0);
}
assert.equal((await run('select count(*)::int as n from public.profiles')).n,6);
await db.exec('set role authenticated');
await asUser(admin);
const setAccess = allowed => run('select public.save_user_permissions_batch($1, $2, $3)',
  [staff, JSON.stringify([{ permission_key: 'attendance.view', is_allowed: allowed }]), '{}']);
await setAccess(false);
await asUser(staff);
await assert.rejects(invoke('home'), /unavailable/);
await asUser(admin);
await setAccess(true);
await asUser(staff);
assert.equal((await invoke('home')).record.id, rid);
await db.exec('reset role');
assert.equal((await run('select count(*)::int as n from public.user_permissions_audit')).n, 2);
await run('update public.profiles set deleted_at=now() where id=$1',[staff]);
await db.exec('set role authenticated');
await assert.rejects(invoke('home'), /unavailable/);
console.log('PASS attendance SQL, role isolation, office, punches, breaks, approval, stale review, totals, migration replay and prototype records');
} finally {await db.close()}
