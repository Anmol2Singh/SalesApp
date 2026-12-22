// In-memory PostgreSQL only. No network connection or application credentials.
import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';

export const ids = Array.from({length: 6}, (_, i) => `0000000${i}-0000-0000-0000-000000000000`);
const migration = name => readFile('supabase/migrations/' + name, 'utf8');

export async function createFixture(sqlPath, {testClock = false} = {}) {
  const db = new PGlite();
  const run = async (sql, params = []) => (await db.query(sql, params)).rows[0];
  const asUser = id => run("select set_config('test.uid',$1,false)", [id]);
  await db.exec(`
    create role authenticated;
    create role anon;
    create schema auth;
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('test.uid',true),'')::uuid$$;
    create type public.user_role as enum ('admin','manager','sales','technician','customer','super_admin');
    create table public.profiles(id uuid primary key, full_name text, role user_role, roles text[],
      is_active boolean, deleted_at timestamptz);
    create table public.office_locations(id uuid primary key, name text);
    create table public.employee_shifts(id uuid primary key, name text);
    create table public.employee_profiles(id uuid primary key, employee_code text unique);
    create table public.attendance_events(id uuid primary key);
    create table public.attendance_records(id integer primary key, notes text);
    insert into public.attendance_records values (1, 'Prototype record');
  `);
  const roles = ['super_admin','manager','sales','technician','customer','sales'];
  for (const [i,role] of roles.entries()) {
    await run('insert into profiles(id,full_name,role,roles,is_active) values ($1,$2,$3,array[$3::user_role::text],$4)',
      [ids[i], 'Test '+i, role, i!==5]);
  }
  const helpers = await migration('048_super_admin_role.sql');
  const checkAdmin = helpers.match(/CREATE OR REPLACE FUNCTION public\.is_super_admin\([\s\S]+?\$\$;/i);
  if (!checkAdmin) throw Error('Missing is_super_admin fixture dependency');
  await db.exec(checkAdmin[0]);
  await db.exec(await migration('20261221000000_user_access_control.sql'));
  const base = sqlPath ? await readFile(sqlPath, 'utf8') : await migration('20261221000001_staff_attendance.sql');
  const sql = base + '\n' + await migration('20261221000002_staff_attendance_edits.sql');
  if (testClock) {
    // Only this in-memory copy uses a controlled clock. Never expose a time parameter in the app.
    await db.exec(`create function auth.test_time() returns timestamptz language sql stable as
      $$ select current_setting('test.now')::timestamptz $$;`);
    await db.exec(sql.replace(/\bnow\(\)/gi,'auth.test_time()'));
  } else {
    await db.exec(sql);
  }
  return {db, sql, run, asUser};
}
