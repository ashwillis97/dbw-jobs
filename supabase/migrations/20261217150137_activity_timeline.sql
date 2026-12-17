create table public.activity(
  id uuid primary key default gen_random_uuid(),
  job_id uuid references public.jobs on delete cascade,
  quote_id uuid references public.quotes on delete cascade,
  kind text not null,
  message text not null,
  actor uuid,
  actor_name text,
  source text not null default 'office',
  created_at timestamptz not null default now());
create index on public.activity(job_id, created_at desc);
create index on public.activity(quote_id, created_at desc);
alter table public.activity enable row level security;
create policy office_read on public.activity for select to authenticated using ((select private.is_office()));

create function private.money(n numeric) returns text language sql immutable set search_path='' as $$ select '£'||to_char(coalesce(n,0),'FM999,999,990.00') $$;
create function private.eng_name(e uuid) returns text language sql stable security definer set search_path='' as $$ select coalesce((select name from public.engineers where id=e),'Unassigned') $$;

create function private.log(p_job uuid, p_quote uuid, p_kind text, p_msg text) returns void language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid(); nm text; rl text;
begin
  if p_job is null and p_quote is null then return; end if;
  select coalesce(nullif(name,''),email), role into nm, rl from public.profiles where user_id=uid;
  insert into public.activity(job_id,quote_id,kind,message,actor,actor_name,source)
  values (p_job,p_quote,p_kind,p_msg,uid,coalesce(nm,'System'),case when rl='engineer' then 'mobile' when uid is null then 'system' else 'office' end);
end $$;

-- jobs
create function private.trg_jobs() returns trigger language plpgsql security definer set search_path='' as $$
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
  if new.sale is distinct from old.sale then
    perform private.log(new.id,null,'Price','Sale price changed from '||private.money(old.sale)||' to '||private.money(new.sale));
  end if;
  return new;
end $$;
create trigger log_jobs after insert or update on public.jobs for each row execute function private.trg_jobs();

-- quotes
create function private.trg_quotes() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then perform private.log(null,new.id,'Quote','Quote '||new.no||' created'); return new; end if;
  if new.status is distinct from old.status then perform private.log(null,new.id,'Status','Quote status changed from '||old.status||' to '||new.status); end if;
  if new.job_id is not null and old.job_id is null then perform private.log(null,new.id,'Quote','Quote accepted, job '||coalesce((select no from public.jobs where id=new.job_id),'')||' created'); end if;
  return new;
end $$;
create trigger log_quotes after insert or update on public.quotes for each row execute function private.trg_quotes();

-- visits
create function private.trg_visits() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end; d text;
begin
  d := to_char(r.date,'Dy DD Mon')||coalesce(' '||r.start_time,'')||coalesce('–'||r.end_time,'');
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Visit','Visit booked: '||private.eng_name(r.engineer_id)||', '||d);
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Visit','Visit removed: '||private.eng_name(r.engineer_id)||', '||d);
  else
    if new.report is distinct from old.report and new.report is not null then
      perform private.log(r.job_id,null,'Visit notes',(case when old.report is null then 'Visit notes added' else 'Visit notes updated' end)||' for '||to_char(r.date,'Dy DD Mon'));
    end if;
    if new.date is distinct from old.date or new.engineer_id is distinct from old.engineer_id or new.start_time is distinct from old.start_time then
      perform private.log(r.job_id,null,'Visit','Visit changed to '||private.eng_name(new.engineer_id)||', '||d);
    end if;
  end if;
  return r;
end $$;
create trigger log_visits after insert or update or delete on public.visits for each row execute function private.trg_visits();

-- timesheets
create function private.trg_timesheets() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
begin
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Time',private.eng_name(r.engineer_id)||' logged '||to_char(r.hours,'FM990.00')||' hrs for '||to_char(r.date,'Dy DD Mon'));
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Time','Time entry removed: '||private.eng_name(r.engineer_id)||', '||to_char(r.hours,'FM990.00')||' hrs, '||to_char(r.date,'Dy DD Mon'));
  elsif new.hours is distinct from old.hours or new.date is distinct from old.date then
    perform private.log(r.job_id,null,'Time','Time entry changed: '||private.eng_name(r.engineer_id)||', '||to_char(new.hours,'FM990.00')||' hrs for '||to_char(new.date,'Dy DD Mon'));
  end if;
  return r;
end $$;
create trigger log_timesheets after insert or update or delete on public.timesheets for each row execute function private.trg_timesheets();

-- costs
create function private.trg_costs() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
begin
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Materials',r.kind||' cost added: '||private.money(r.amount)||coalesce(' ('||r.supplier||')',''));
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Materials',r.kind||' cost removed: '||private.money(r.amount));
  elsif new.amount is distinct from old.amount then perform private.log(r.job_id,null,'Materials',r.kind||' cost changed from '||private.money(old.amount)||' to '||private.money(new.amount));
  end if;
  return r;
end $$;
create trigger log_costs after insert or update or delete on public.costs for each row execute function private.trg_costs();

-- invoices
create function private.trg_invoices() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then perform private.log(new.job_id,null,'Invoice','Invoice '||new.no||' raised: '||private.money(new.net)||' + VAT');
  elsif new.status is distinct from old.status then perform private.log(new.job_id,null,'Invoice','Invoice '||new.no||' marked '||new.status);
  end if;
  return new;
end $$;
create trigger log_invoices after insert or update on public.invoices for each row execute function private.trg_invoices();

-- purchase orders
create function private.trg_pos() returns trigger language plpgsql security definer set search_path='' as $$
declare tot numeric := (select coalesce(sum(coalesce((l->>'qty')::numeric,0)*coalesce((l->>'cost')::numeric,0)),0) from jsonb_array_elements(new.lines) l);
begin
  if tg_op='INSERT' then perform private.log(new.job_id,case when new.job_id is null then new.quote_id end,'Purchase order',new.no||' raised: '||new.supplier||', '||private.money(tot));
  else
    if new.status is distinct from old.status then perform private.log(new.job_id,case when new.job_id is null then new.quote_id end,'Purchase order',new.no||' marked '||new.status); end if;
    if new.job_id is not null and old.job_id is distinct from new.job_id then perform private.log(new.job_id,null,'Purchase order',new.no||' linked to this job ('||private.money(tot)||')'); end if;
  end if;
  return new;
end $$;
create trigger log_pos after insert or update on public.purchase_orders for each row execute function private.trg_pos();

-- sign-off
create function private.trg_signoffs() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then
    perform private.log(new.job_id,null,'Signature','Engineer signature captured ('||coalesce(new.engineer_name,'')||')');
    if new.customer_unavailable then perform private.log(new.job_id,null,'Signature','Customer not available to sign: '||coalesce(new.unavailable_reason,''));
    else perform private.log(new.job_id,null,'Signature','Customer signature captured ('||coalesce(new.customer_name,'')||')'); end if;
  elsif new.sent_at is not null and old.sent_at is null then
    perform private.log(new.job_id,null,'Job sheet','Job sheet sent to customer');
  end if;
  return new;
end $$;
create trigger log_signoffs after insert or update on public.signoffs for each row execute function private.trg_signoffs();

-- photos & files
create function private.trg_photos() returns trigger language plpgsql security definer set search_path='' as $$
begin
  perform private.log(new.job_id,null,'Photo','Photo added'||coalesce(' for visit '||(select to_char(date,'Dy DD Mon') from public.visits where id=new.visit_id),''));
  return new;
end $$;
create trigger log_photos after insert on public.job_photos for each row execute function private.trg_photos();

create function private.trg_attachments() returns trigger language plpgsql security definer set search_path='' as $$
declare j uuid; q uuid;
begin
  if new.po_id is not null then select job_id, case when job_id is null then quote_id end into j,q from public.purchase_orders where id=new.po_id;
    perform private.log(j,q,'File','Receipt added to '||(select no from public.purchase_orders where id=new.po_id)||': '||new.name);
  else perform private.log(new.job_id,case when new.job_id is null then new.quote_id end,'File','File added: '||new.name); end if;
  return new;
end $$;
create trigger log_attachments after insert on public.attachments for each row execute function private.trg_attachments();

revoke execute on all functions in schema private from public, anon;
grant execute on function private.is_office(), private.my_engineer_id(), private.my_job_ids() to authenticated;

alter publication supabase_realtime add table public.activity;

-- keep entries from one action in order
alter table public.activity alter column created_at set default clock_timestamp();
