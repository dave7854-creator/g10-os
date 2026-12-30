-- Additive only. No changes to the shop, employees, Auth users or staff access.
begin;
create schema fp_pin_v1;
revoke all on schema fp_pin_v1 from public, anon, authenticated;
create table fp_pin_v1.devices (
  device uuid primary key,
  staff uuid not null,
  employee uuid not null,
  auth_session uuid not null,
  proof_hash bytea not null,
  wrapping text not null default (gen_random_uuid()::text || gen_random_uuid()::text),
  failures integer not null default 0,
  retry_after timestamptz,
  last_used timestamptz not null default now(),
  revoked boolean not null default false
);
alter table fp_pin_v1.devices enable row level security;
revoke all on fp_pin_v1.devices from public, anon, authenticated;

-- Only the signed-in staff member can pair a device with their own Auth session.
-- Employee is a shop profile reference, never an authorization claim.
create function public.fp_pair_v1(p_device uuid, p_employee uuid, p_proof text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  sid uuid := (auth.jwt()->>'session_id')::uuid;
  secret text;
begin
  if actor is null or p_employee is null or p_device is null
     or p_proof is null or p_proof !~ '^[a-f0-9]{64}$'
     or not exists (select 1 from fortpeck_staff_import.staff_access where auth_user_id=actor and active)
     or not exists (select 1 from auth.sessions where id=sid and user_id=actor and created_at > now() - interval '5 minutes')
     or not coalesce((auth.jwt()->'amr') @> '[{"method":"password"}]'::jsonb,false)
  then raise exception 'Fresh staff password sign-in required' using errcode='42501'; end if;
  insert into fp_pin_v1.devices (device,staff,employee,auth_session,proof_hash)
  values (p_device,actor,p_employee,sid,sha256(convert_to(p_proof,'UTF8')))
  returning wrapping into secret;
  return secret;
end $$;

-- Only releases one share of an encryption key. No account, PIN or Auth
-- credential is returned. Failure counters must commit, so never raise on a miss.
create function public.fp_unlock_v1(p_device uuid, p_proof text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  d fp_pin_v1.devices%rowtype;
begin
  if p_proof is null or p_proof !~ '^[a-f0-9]{64}$' then return null; end if;
  select * into d from fp_pin_v1.devices where device=p_device for update;
  if not found or d.revoked or d.retry_after > now() or d.last_used < now() - interval '90 days'
     or not exists (select 1 from fortpeck_staff_import.staff_access where auth_user_id=d.staff and active)
     or not exists (select 1 from auth.sessions where id=d.auth_session and user_id=d.staff)
  then return null; end if;
  if sha256(convert_to(p_proof,'UTF8')) <> d.proof_hash then
    update fp_pin_v1.devices set failures=d.failures+1,
      retry_after=case when d.failures>=4 then now()+interval '15 minutes' end,
      revoked=d.failures>=9 where device=p_device;
    return null;
  end if;
  update fp_pin_v1.devices set failures=0,retry_after=null,last_used=now() where device=p_device;
  return jsonb_build_object('share',d.wrapping,'employee',d.employee,'staff',d.staff);
end $$;

create function public.fp_forget_v1(p_device uuid)
returns void language sql security definer set search_path = '' as $$
  update fp_pin_v1.devices set revoked=true where device=p_device and staff=auth.uid();
$$;
revoke all on function public.fp_pair_v1(uuid,uuid,text), public.fp_unlock_v1(uuid,text), public.fp_forget_v1(uuid) from public,anon,authenticated;
grant execute on function public.fp_pair_v1(uuid,uuid,text), public.fp_forget_v1(uuid) to authenticated;
grant execute on function public.fp_unlock_v1(uuid,text) to anon;
commit;
