// Run against a fresh LOCAL Supabase stack with phone password authentication enabled.
// The host check keeps all test account creation off hosted projects.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
const base=process.env.TEST_SUPABASE_URL || 'http://127.0.0.1:54321';
if (!['127.0.0.1','localhost'].includes(new URL(base).hostname)) throw Error('Use a local test stack');
const key=process.env.TEST_PUBLIC_KEY;
if (!key) throw Error('Set TEST_PUBLIC_KEY to the local anon or publishable key');
const phone=i=>'+91900088000'+i;
const secret=()=>randomUUID()+'Aa1';
async function request(path,{data,token,method}={}) {
  const res=await fetch(base+path,{method:method??(data?'POST':'GET'),headers:{apikey:key,Authorization:'Bearer '+(token??key),'Content-Type':'application/json'},body:data?JSON.stringify(data):undefined});
  const text=await res.text();
  if (!res.ok) throw Error(path+' '+res.status+' '+text.slice(0,240));
  return text?JSON.parse(text):null;
}
const auth=(action,data)=>request('/auth/v1/'+action,{data});
const account=(data,token)=>request('/functions/v1/accounts',{data,token});
const rpc=(name,data,token)=>request('/rest/v1/rpc/'+name,{data,token});
const list=(name,token,filter='')=>request('/rest/v1/'+name+'?select=*'+filter,{token});
const act=(who,action,data,op=randomUUID())=>rpc('operate',{op,action,data},who);
const ownerPassword=secret();
const registration={action:'owner_signup',phone:phone(0),password:ownerPassword,full_name:'Test Owner',restaurant_name:'HTTP Test Restaurant',contact_email:'owner@example.test'};
await account(registration);
await assert.rejects(account({...registration,password:secret()}), /400/);
const owner=(await auth('token?grant_type=password',{phone:phone(0),password:ownerPassword})).access_token;
await rpc('open_restaurant',{full_name:'Test Owner',restaurant_name:'HTTP Test Restaurant',contact_email:'owner@example.test'},owner);
await assert.rejects(rpc('open_restaurant',{full_name:'Test Owner',restaurant_name:'Second',contact_email:'owner@example.test'},owner));
async function hire(who,role,i) {
  const temporary=secret(), permanent=secret(), registered=phone(i);
  const {login_id}=await account({action:'invite',name:'Test '+role,phone:registered,role,designation:role,password:temporary,joining_date:'2026-01-01',active:true},who);
  const {refresh_token}=await account({action:'login',login_id,password:temporary});
  const first=await auth('token?grant_type=refresh_token',{refresh_token});
  await assert.rejects(act(first.access_token,'check_in',{}));
  await assert.rejects(account({action:'change_password',current_password:secret(),new_password:permanent},first.access_token), /401/);
  await account({action:'change_password',current_password:temporary,new_password:permanent},first.access_token);
  await assert.rejects(account({action:'login',login_id,password:temporary}), /401/);
  await assert.rejects(account({action:'change_password',current_password:permanent,new_password:secret()},first.access_token), /401/);
  await assert.rejects(act(first.access_token,'check_in',{}));
  const changed=await account({action:'login',login_id,password:permanent});
  const session=await auth('token?grant_type=refresh_token',{refresh_token:changed.refresh_token});
  await act(session.access_token,'check_in',{});
  return session.access_token;
}
const manager=await hire(owner,'manager',1);
const waiter=await hire(manager,'waiter',2);
const chef=await hire(manager,'chef',3);
const cashier=await hire(manager,'cashier',4);
const cleaner=await hire(manager,'cleaner',5);
await assert.rejects(rpc('replay_operation',{expected_actor:randomUUID(),op:randomUUID(),action:'check_out',data:{}},waiter));
const table=(await list('restaurant_tables',waiter,'&number=eq.5'))[0];
const menu=await list('menu_items',waiter);
const line=(name,quantity)=>{const m=menu.find(i=>i.name===name);return {id:m.id,price:m.price,quantity,instructions:''};};
const initial=await act(waiter,'order',{table_id:table.id,kind:'dine-in',lines:[line('Chicken Curry',1),line('Butter Naan',2)]});
const order_id=initial.order_id;
async function serve(ticket_id) {
  await act(chef,'start',{order_id,ticket_id});await act(chef,'ready',{order_id,ticket_id});
  await act(waiter,'serve',{order_id,ticket_id});
}
await serve(initial.ticket_id);
const next=await act(waiter,'add',{order_id,version:2,lines:[line('Chicken 65',1)]});
assert.equal((await list('kitchen_ticket_items',chef,'&ticket_id=eq.'+next.ticket_id)).length,1);
await serve(next.ticket_id);
const op=randomUUID(),payment={order_id,version:4,cash:30000,online:32000};
await act(waiter,'pay',payment,op);await act(waiter,'pay',payment,op);
const bill=await act(cashier,'bill',{order_id});assert.equal(bill.snapshot.order.total,62000);
assert.deepEqual(await act(cashier,'bill',{order_id}),bill);
const task=(await list('table_cleaning_tasks',cleaner,'&order_id=eq.'+order_id))[0];
await act(cleaner,'clean_start',{id:task.id});await act(cleaner,'clean_done',{id:task.id});
assert.equal((await list('restaurant_tables',waiter,'&id=eq.'+table.id))[0].status,'available');
for(const user of [owner,manager]){
 assert.equal((await list('orders',user,'&status=eq.completed')).length,1);
 assert.equal((await list('payments',user))[0].received,62000);
 assert.deepEqual(Object.fromEntries((await list('payment_splits',user)).map(r=>[r.method,r.amount])),{cash:30000,online:32000});
}
for(const user of [manager,waiter,chef,cashier,cleaner])await act(user,'check_out',{});
console.log('PASS HTTP password-only owner signup, staff provisioning, first-password changes, assigned-ID login, attendance and Table 5 through billing and cleaning');
