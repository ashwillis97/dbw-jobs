alter table public.jobs add column work_summary text;

create or replace function private.trg_jobs() returns trigger language plpgsql security definer set search_path='' as $function$
declare added text; removed text;
begin
  if tg_op='INSERT' then
    perform private.log(new.id,null,'Job','Job '||new.no||' created'||coalesce(' from quote '||(select no from public.quotes where id=new.quote_id),''));
    return new;
  end if;
  if new.status is distinct from old.status then
    perform private.log(new.id,null,'Status','Status changed from '||old.status||' to '||new.status);
  end if;
  if new.team is distinct from old.team then
    select string_agg(e.name,', ') into added from public.engineers e where e.id=any(new.team) and not e.id=any(old.team);
    select string_agg(e.name,', ') into removed from public.engineers e where e.id=any(old.team) and not e.id=any(new.team);
    if added is not null then perform private.log(new.id,null,'Engineers','Assigned '||added); end if;
    if removed is not null then perform private.log(new.id,null,'Engineers','Removed '||removed); end if;
  end if;
  perform private.diff_log(new.id,null,'Job details',null,to_jsonb(old),to_jsonb(new),
    '{"title":["Job title","text"],"customer_id":["Customer","customer"],"site":["Site","text"],"order_no":["Order no.","text"],"due":["Target date","date"],"sale":["Sale price","money"],"est_mat":["Estimated materials","money"],"est_lab":["Estimated labour","money"],"description":["Description","long"],"work_summary":["Overall job comments","long"]}'::jsonb);
  return new;
end $function$;

drop function public.engineer_jobs();
create function public.engineer_jobs() returns table(id uuid, no text, title text, status text, site text, description text, due date, order_no text, team uuid[], customer_name text, customer_contact text, customer_phone text, customer_address text, work_summary text)
 language sql stable security definer set search_path='' as $$
  select j.id,j.no,j.title,j.status,j.site,j.description,j.due,j.order_no,j.team,c.name,c.contact,c.phone,c.address,j.work_summary
  from public.jobs j left join public.customers c on c.id=j.customer_id
  where (select private.my_engineer_id()) = any(j.team) $$;

create function public.engineer_set_summary(p_job uuid, p_text text) returns void language plpgsql security definer set search_path='' as $$
begin
  update public.jobs set work_summary=nullif(left(p_text,10000),'') where id=p_job and (select private.my_engineer_id())=any(team);
  if not found then raise exception 'You are not assigned to this job'; end if;
end $$;

revoke execute on function public.engineer_jobs(), public.engineer_set_summary(uuid,text) from public, anon;
grant execute on function public.engineer_jobs(), public.engineer_set_summary(uuid,text) to authenticated;
