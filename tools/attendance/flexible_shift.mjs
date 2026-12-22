// Exercise local PostgreSQL with synthetic identities, office and IST times.
import assert from 'node:assert/strict';
import { createFixture, ids } from './fixture.mjs';
const { db, run, asUser } = await createFixture(undefined, {testClock:true});
const [admin,manager,staff] = ids;
const at = (time,date='2026-12-21') =>
  run("select set_config('test.now',$1,false)", [date+' '+time+'+05:30']);
const home = async () => (await run('select public.staff_attendance_home() as h')).h;
const configure = async (action,data) =>
  (await run('select public.staff_attendance_configure($1,$2) as id',[action,JSON.stringify(data)])).id;
const punch = (event,id=null,offset=0,accuracy=6) =>
  run('select public.staff_attendance_punch($1,$2,$3,$4,$5)',[event,18.56+offset/111195,73.91,accuracy,id]);
const correction = (day,start,end) =>
  run("select public.staff_attendance_request($1,$2,$3,'Missed checkout')",[day,start,end]);
try {
  await db.exec('set role authenticated');
  await asUser(admin);
  await at('09:29:59');
  const office_id=await configure('office',{name:'Test',address:'Test Road',lat:18.56,lng:73.91,radius:100});
  const shift_id=await configure('shift',{name:'Flex',start:'09:30',end:'18:00',hours:8,grace:30,
    flexible_start:true,sunday_off:true});
  await configure('assign',{id:manager,office_id,shift_id,attendance_optional:true});
  await configure('assign',{id:staff,office_id,shift_id,manager_id:manager});
  await asUser(manager);
  assert.equal((await home()).employee.attendance_optional,true);
  await asUser(staff);
  assert.equal((await home()).employee.manager_name,'Test 1');
  assert.equal((await home()).employee.attendance_optional,false);
  await assert.rejects(punch('check_in'), /opens at 09:30/);
  await at('09:30:00');
  await assert.rejects(punch('check_in',null,101),/Outside/);
  await assert.rejects(punch('check_in',null,0,101),/accuracy/);
  await punch('check_in',null,99);
  const first=(await home()).record;
  assert.equal(first.is_late,false);
  await at('13:00');
  await assert.rejects(punch('break_start',first.id,101),/Outside/);
  await punch('break_start',first.id);
  await at('13:30');
  await assert.rejects(punch('break_end',first.id,101),/Outside/);
  await punch('break_end',first.id);
  await at('18:00');
  await assert.rejects(punch('check_out',first.id,101),/Outside/);
  await punch('check_out',first.id);
  const full=(await home()).record;
  assert.equal(full.total_working_minutes,480);
  assert.equal(full.is_early_departure,false);
  assert.equal(full.overtime_minutes,0);

  const tue='2026-12-22',wed='2026-12-23',sat='2026-12-26',sun='2026-12-27';
  await at('10:00',tue);
  await punch('check_in');
  const second=(await home()).record;
  assert.equal(second.is_late,false);
  await at('17:59:59',tue);
  await punch('check_out',second.id);
  assert.equal((await home()).record.is_early_departure,true);
  await at('10:01',wed);
  await punch('check_in');
  const third=(await home()).record;
  assert.equal(third.is_late,true);
  await at('18:00',wed);
  await punch('check_out',third.id);
  assert.equal((await home()).record.is_early_departure,true);
  await at('18:30',wed);
  await correction(wed,'10:01','18:01');
  await asUser(manager);
  const requests = (await run("select public.staff_attendance_requests() as r")).r;
  assert.equal(requests.length,1);
  await run('select public.staff_attendance_review($1,true)',[requests[0].id]);
  await asUser(staff);
  const corrected=(await home()).record;
  assert.equal(corrected.is_early_departure,false);
  assert.equal(corrected.is_late,true);
  assert.equal(corrected.total_working_minutes,480);

  await at('16:30',sat);
  await punch('check_in');
  const fourth=(await home()).record;
  await at('00:30',sun);
  await punch('check_out',fourth.id);
  await at('10:00',sun);
  await assert.rejects(punch('check_in'),/weekly off/);
  await at('18:30',sun);
  await assert.rejects(correction(sun,'09:30','17:30'),/weekly off/);
  assert.equal((await home()).record,null);
  await asUser(manager);
  const rows=(await run('select public.staff_attendance_list($1,$2,true) as r',['2026-12-21',sun])).r;
  assert.equal(rows.length,4);
  assert.equal(rows.filter(r=>r.is_early_departure).length,1);
  assert.equal(rows[0].total_working_minutes,480);
  console.log('PASS flexible shift, 100 m geofence, timed check-in, breaks, late/early, corrections, Sunday and optional attendance');
} finally {await db.close()}
