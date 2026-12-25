create table private.login_limits (identifier text primary key, since timestamptz not null, attempts int not null);
create function public.permit_login(identifier text) returns boolean language plpgsql security definer set search_path='' as $$
declare allowed boolean;
begin
 insert into private.login_limits as l values(identifier,now(),1)
 on conflict on constraint login_limits_pkey do update set
 attempts=case when l.since < now()-interval '5 minutes' then 1 else l.attempts+1 end,
 since=case when l.since < now()-interval '5 minutes' then now() else l.since end returning attempts<=10 into allowed;
 return allowed;
end $$;
revoke all on function public.permit_login(text) from public,anon,authenticated;
grant execute on function public.permit_login(text) to service_role;
grant select on public.profiles,public.employees,public.notifications,public.device_tokens to service_role;
grant update(reset_required) on public.profiles to service_role;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('menu-images','menu-images',true,5242880,array['image/jpeg','image/png','image/webp']);
create policy menu_image_upload on storage.objects for insert to authenticated with check(bucket_id='menu-images' and (storage.foldername(name))[1]=(select (private.me()).branch_id)::text and (select (private.me()).role) in ('owner','manager'));

