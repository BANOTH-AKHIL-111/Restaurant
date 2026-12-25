import { createClient } from "npm:@supabase/supabase-js@2.89.0";
const url = Deno.env.get("SUPABASE_URL")!;
const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const opts = {auth:{persistSession:false,autoRefreshToken:false}};
const isPhone = (value: unknown): value is string =>
  typeof value === "string" && /^\+[1-9]\d{7,14}$/.test(value);
const isPassword = (value: unknown): value is string =>
  typeof value === "string" && value.length >= 10 && value.length <= 72;
const isLabel = (value: unknown): value is string =>
  typeof value === "string" && value.trim().length > 0 && value.trim().length <= 120;
const reply = (body: unknown, status=200) => Response.json(body,{status});
Deno.serve(async req => {
  if(req.method!=="POST") return reply({error:"POST required"},405);
  try {
    const d=await req.json();
    const admin=createClient(url,service,opts);
    const auth=createClient(url,anon,opts);
    if(d.action==="login"){
      const id=String(d.login_id).trim().toUpperCase();
      if(!/^[A-Z]{3}[0-9]{3,18}$/.test(id)) return reply({error:"Invalid login"},401);
      const {data:allowed,error:limit}=await admin.rpc("permit_login",{identifier:id});
      if(limit || !allowed) return reply({error:"Please try again later"},429);
      const {data:employee}=await admin.from("employees").select("profiles!inner(phone,active)").eq("login_id",id).maybeSingle();
      const profile=employee?.profiles as unknown as {phone:string,active:boolean}|undefined;
      if(!profile?.active) return reply({error:"Invalid login"},401);
      const {data:session,error}=await auth.auth.signInWithPassword({phone:profile.phone,password:d.password});
      if(error) return reply({error:"Invalid login"},401);
      return reply({refresh_token:session.session!.refresh_token});
    }
    if (d.action === "owner_signup") {
      if (!isPhone(d.phone) || !isPassword(d.password) ||
          !isLabel(d.full_name) || !isLabel(d.restaurant_name) ||
          typeof d.contact_email !== "string" ||
          !/^[^ @]+@[^ @]+\.[^ @]+$/.test(d.contact_email) ||
          d.contact_email.length > 254) {
        return reply({error:"Check name, restaurant, email, mobile and password (10–72 characters)."},400);
      }
      // Rate-limit public account creation. Edge supplies the forwarded address.
      const address = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown";
      for (const identifier of ["owner-signup:"+address, "owner-number:"+d.phone]) {
        const {data:allowed,error}=await admin.rpc("permit_login",{identifier});
        if(error || !allowed) return reply({error:"Please try again later"},429);
      }
      // The mobile number is a login ID. No claim of possession is made.
      // Never update or grant privileges to an existing account from this path.
      const {error}=await admin.auth.admin.createUser({
        phone:d.phone, password:d.password, phone_confirm:true,
        app_metadata:{owner_enrollment:"password"},
        user_metadata:{
          full_name:d.full_name.trim(),
          restaurant_name:d.restaurant_name.trim(),
          contact_email:d.contact_email.trim(),
        },
      });
      if(error) return reply({error:"Could not create account. If you already registered this number, sign in."},400);
      return reply({ok:true},201);
    }
    const jwt=req.headers.get("Authorization")?.replace(/^Bearer /i,"");
    if(!jwt) return reply({error:"Sign in required"},401);
    const caller=createClient(url,anon,{...opts,global:{headers:{Authorization:"Bearer "+jwt}}});
    const {data:{user},error:sessionError}=await admin.auth.getUser(jwt);
    if(!user) return reply({error:sessionError?.code === "session_not_found"
      ? "Your session has ended. Sign out and sign in again with your latest password."
      : "Sign in required"},401);
    const {data:p}=await caller.from("profiles").select("*").eq("id",user.id).single();
    if (d.action === "change_password") {
      if (!p?.active || !user.phone) return reply({error:"Account unavailable"},403);
      if (!isPassword(d.new_password) || typeof d.current_password !== "string" ||
          d.current_password === d.new_password) {
        return reply({error:"Choose a different password with 10–72 characters."},400);
      }
      const {data:allowed,error:limit}=await admin.rpc("permit_login",{identifier:"change:"+user.id});
      if(limit || !allowed) return reply({error:"Please try again later"},429);
      const {data:verified,error:invalid}=await auth.auth.signInWithPassword({
        phone:user.phone, password:d.current_password,
      });
      if(invalid || verified.user?.id !== user.id) return reply({error:"Current password is incorrect"},401);
      const {error:changed}=await admin.auth.admin.updateUserById(user.id,{password:d.new_password});
      if(changed) throw changed;
      // Auth's admin password update revokes existing sessions atomically.
      // The reauthentication token is already revoked at this point.
      const {error:cleared}=await admin.from("profiles").update({reset_required:false}).eq("id",user.id);
      if(cleared) throw cleared;
      return reply({ok:true});
    }
    if (d.action !== "invite") return reply({error:"Unknown account action"},400);
    const jobs=["waiter","chef","cashier","cleaner","other",...(p?.role==="owner"?["manager"]:[])];
    if(!p?.active || p.reset_required || !["manager","owner"].includes(p.role) || !jobs.includes(d.role)) return reply({error:"Unauthorized role"},403);
    if(!/^\+[1-9]\d{7,14}$/.test(d.phone)||String(d.password).length<10 || !String(d.name||"").trim()) return reply({error:"Check name, phone and temporary password"},400);
    const {data:created,error}=await admin.auth.admin.createUser({phone:d.phone,password:d.password,phone_confirm:true,app_metadata:{staff:true,inviter:user.id}});
    if(error) return reply({error:"Could not create account. Check the registered number."},400);
    const {data:login,error:registration}=await caller.rpc("register_employee",{uid:created.user.id,full_name:d.name,job:d.role,designation:d.designation,joined:d.joining_date,enabled:d.active});
    if(registration){await admin.auth.admin.deleteUser(created.user.id);throw registration;}
    return reply({login_id:login});
  } catch {return reply({error:"Account request failed"},400);}
});

