// Private stdin/stdout connection for setup_flow_test.dart. No HTTP listener.
import { createInterface } from 'node:readline';
import { createFixture, ids } from './fixture.mjs';

const { db, run, asUser } = await createFixture();
const functions = new Map([
  ['staff_attendance_home', []],
  ['staff_attendance_setup', []],
  ['staff_attendance_configure', ['p_action','p_data']],
  ['staff_attendance_edit', ['p_action','p_data']],
  ['staff_attendance_punch', ['p_event','p_lat','p_lng','p_accuracy','p_record']],
  ['staff_attendance_list', ['p_from','p_to','p_team']],
  ['staff_attendance_requests', []],
]);

try {
  await db.exec('set role authenticated');
  for await (const line of createInterface({input: process.stdin})) {
    if (line === 'end') break;
    try {
      const {name, uid, params} = JSON.parse(line);
      const args = functions.get(name);
      if (!ids.includes(uid) || !args || Object.keys(params).length !== args.length ||
          !args.every(k => Object.hasOwn(params,k))) throw Error('Unexpected test call');
      await asUser(uid);
      const sql = args.map((key,i) => key + ' => $' + (i+1)).join(',');
      const values = args.map(k => k === 'p_data' ? JSON.stringify(params[k]) : params[k]);
      const result = await run('select public.'+name+'('+sql+') as data', values);
      console.log(JSON.stringify(result));
    } catch (error) {
      console.log(JSON.stringify({error: error.message}));
    }
  }
} finally {
  process.stdin.unref();
  await db.close();
}
