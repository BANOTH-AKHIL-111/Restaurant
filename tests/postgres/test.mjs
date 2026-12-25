import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {mkdtemp, readFile, readdir} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import EmbeddedPostgres from 'embedded-postgres';

const db = new EmbeddedPostgres({
  databaseDir: await mkdtemp(join(tmpdir(), 'restaurant-pg-')),
  port: Number(process.env.TEST_PG_PORT || 55439),
  password: randomUUID(), persistent: false,
  postgresFlags: ['-c', 'listen_addresses=127.0.0.1', '-c', 'wal_level=logical'],
  onLog() {},
});
await db.initialise();
await db.start();
const clients = [];
async function connect() {
  const c=db.getPgClient('postgres','127.0.0.1');
  await c.connect(); clients.push(c); return c;
}
try {
  const admin=await connect();
  // Narrow platform fixtures for database-only tests. No hosted API or SMS is used.
  await admin.query(`
    create schema auth;
    create table auth.users(id uuid primary key,phone text,phone_confirmed_at timestamptz,raw_app_meta_data jsonb);
    create table auth.sessions(id uuid primary key,user_id uuid references auth.users);
    create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    create role anon; create role authenticated; create role service_role;
    grant usage on schema auth to authenticated;
    create publication supabase_realtime;
    create schema storage;
    create table storage.buckets(id text,name text,public bool,file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(name text,bucket_id text);
    create function storage.foldername(text) returns text[] language sql as $$select string_to_array($1,'/')$$;
  `);
  const migrations=new URL('../../supabase/migrations/',import.meta.url);
  for(const name of (await readdir(migrations)).sort()) {
    await admin.query(await readFile(new URL(name,migrations),'utf8'));
  }
  for(const name of ['workflow.sql','isolation.sql']) {
    await admin.query(await readFile(new URL('../'+name,import.meta.url),'utf8'));
    console.log('PASS '+name);
  }

  const owner=randomUUID(), waiters=[randomUUID(), randomUUID()], chef=randomUUID(), cashier=randomUUID();
  await admin.query("insert into auth.users values($1,'919876540010',now(),'{}')",[owner]);
  await admin.query("select set_config('request.jwt.claim.sub',$1,false)",[owner]);
  await admin.query("select open_restaurant('Test Owner','Race test','owner@example.test')");
  let serial=11;
  for(const [id,job] of [[waiters[0],'waiter'],[waiters[1],'waiter'],[chef,'chef'],[cashier,'cashier']]) {
    await admin.query('insert into auth.users values($1,$2,now(),$3)',[id,'9198765400'+serial++,{staff:true,inviter:owner}]);
    await admin.query('select register_employee($1,$2,$2,$2,current_date,true)',[id,job]);
    await admin.query('update profiles set reset_required=false where id=$1',[id]);
  }
  async function session(id) {
    const c=await connect();
    await c.query('set role authenticated');
    await c.query("select set_config('request.jwt.claim.sub',$1,false)",[id]);
    return c;
  }
  const sessions=await Promise.all(waiters.map(session));
  const table=(await admin.query('select id from restaurant_tables where number=5')).rows[0];
  const item=(await admin.query("select id,price from menu_items where name='Chicken Curry'")).rows[0];
  const payload={kind:'dine-in',table_id:table.id,lines:[{...item,quantity:1}]};
  async function cmd(c,action,data,op=randomUUID()) {
    return (await c.query('select operate($1,$2,$3) as result',[op,action,data])).rows[0].result;
  }
  const race=await Promise.allSettled(sessions.map(c=>cmd(c,'order',payload)));
  assert.equal(race.filter(r=>r.status==='fulfilled').length,1);
  assert.match(race.find(r=>r.status==='rejected').reason.message,/Table unavailable/);
  const winner=race.findIndex(r=>r.status==='fulfilled');
  const {order_id,ticket_id}=race[winner].value;
  assert.equal((await sessions[1-winner].query('select * from orders')).rowCount,0);
  await assert.rejects(cmd(sessions[1-winner],'cancel',{order_id,version:1}),/Assigned waiter/);
  await cmd(await session(chef),'ready',{order_id,ticket_id});
  await cmd(sessions[winner],'serve',{order_id,ticket_id});
  const otherDevice=await session(waiters[winner]);
  const op=randomUUID(),payment={order_id,version:2,cash:35000,online:0};
  const [a,b]=await Promise.all([cmd(sessions[winner],'pay',payment,op),cmd(otherDevice,'pay',payment,op)]);
  assert.deepEqual(a,b);
  await assert.rejects(cmd(otherDevice,'pay',payment),/already closed/);
  const cashSessions=await Promise.all([session(cashier),session(cashier)]);
  const bills=await Promise.all(cashSessions.map(c=>cmd(c,'bill',{order_id})));
  assert.deepEqual(bills[0],bills[1]);
  const totals=(await admin.query('select count(*)::int as payments,sum(received)::int as received,sum(change)::int as change from payments')).rows[0];
  assert.deepEqual(totals,{payments:1,received:30000,change:5000});
  const assigned=await cmd(sessions[winner],'order',{...payload,kind:'takeaway',table_id:null});
  const {rows:[employee]}=await admin.query('select * from employees where profile_id=$1',[waiters[winner]]);
  // PostgreSQL date values must use their REST representation for optimistic comparisons.
  const {rows:[{previous}]}=await admin.query('select to_jsonb(e) previous from employees e where id=$1',[employee.id]);
  await admin.query("select manage('employees',$1)",[{id:employee.id,previous,name:'Removed waiter',role:'waiter',designation:'Service',joining_date:previous.joining_date,active:false}]);
  await assert.rejects(cmd(sessions[winner],'cancel',{order_id:assigned.order_id,version:1}),/active account/i);
  await admin.query('select assign_open_order($1,$2,1)',[assigned.order_id,waiters[1-winner]]);
  await cmd(sessions[1-winner],'cancel',{order_id:assigned.order_id,version:2});
  console.log('PASS immediate deactivation and authorized reassignment during an open meal');
  console.log('PASS concurrent table assignment, assigned waiter isolation, duplicate payment replay, cash change and concurrent bill generation');
} finally {
  await Promise.all(clients.map(c=>c.end()));
  await db.stop();
}
