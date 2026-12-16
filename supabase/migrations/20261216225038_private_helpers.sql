create schema if not exists private;
grant usage on schema private to authenticated;
alter function public.is_office() set schema private;
alter function public.my_engineer_id() set schema private;
alter function public.my_job_ids() set schema private;
create or replace function private.my_job_ids() returns setof uuid language sql stable security definer set search_path='' as $$
  select j.id from public.jobs j where (select private.my_engineer_id()) = any(j.team) $$;
create or replace function public.set_ts_rate() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' or new.engineer_id is distinct from old.engineer_id then
    new.rate := coalesce((select e.rate from public.engineers e where e.id=new.engineer_id),0);
  elsif not private.is_office() then
    new.rate := old.rate;
  end if;
  return new;
end $$;
create or replace function public.engineer_jobs() returns table(id uuid, no text, title text, status text, site text, description text, due date, order_no text, team uuid[], customer_name text, customer_contact text, customer_phone text, customer_address text)
language sql stable security definer set search_path='' as $$
  select j.id,j.no,j.title,j.status,j.site,j.description,j.due,j.order_no,j.team,c.name,c.contact,c.phone,c.address
  from public.jobs j left join public.customers c on c.id=j.customer_id
  where (select private.my_engineer_id()) = any(j.team) $$;
create or replace function public.engineer_set_status(p_job uuid, p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
  if p_status not in ('In progress','On hold','Complete') then raise exception 'That status can only be set by the office'; end if;
  update public.jobs set status=p_status where id=p_job and (select private.my_engineer_id())=any(team);
  if not found then raise exception 'You are not assigned to this job'; end if;
end $$;
revoke execute on function public.set_ts_rate() from public, anon, authenticated;
revoke execute on function public.engineer_jobs(), public.engineer_set_status(uuid,text), public.staff_names() from public, anon;
grant execute on function public.engineer_jobs(), public.engineer_set_status(uuid,text), public.staff_names() to authenticated;

