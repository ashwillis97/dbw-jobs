-- skip entries for a job/quote that is being deleted (cascades)
create or replace function private.log(p_job uuid, p_quote uuid, p_kind text, p_msg text) returns void language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid(); nm text; rl text;
begin
  if p_job is not null and not exists(select 1 from public.jobs where id=p_job) then p_job := null; end if;
  if p_quote is not null and not exists(select 1 from public.quotes where id=p_quote) then p_quote := null; end if;
  if p_job is null and p_quote is null then return; end if;
  select coalesce(nullif(name,''),email), role into nm, rl from public.profiles where user_id=uid;
  insert into public.activity(job_id,quote_id,kind,message,actor,actor_name,source)
  values (p_job,p_quote,p_kind,left(p_msg,1000),uid,coalesce(nm,'System'),case when rl='engineer' then 'mobile' when uid is null then 'system' else 'office' end);
end $$;

-- readable value for a changed field
create function private.fmt(v jsonb, t text) returns text language plpgsql stable security definer set search_path='' as $$
begin
  if v is null or v='null'::jsonb or v='""'::jsonb then return 'blank'; end if;
  case t
    when 'money' then return private.money((v#>>'{}')::numeric);
    when 'num' then return trim(to_char((v#>>'{}')::numeric,'FM999,990.##'),'.');
    when 'date' then return to_char((v#>>'{}')::date,'Dy DD Mon YYYY');
    when 'customer' then return coalesce((select name from public.customers where id=(v#>>'{}')::uuid),'unknown customer');
    when 'engineer' then return private.eng_name((v#>>'{}')::uuid);
    else return '"'||left(v#>>'{}',120)||'"';
  end case;
end $$;

-- log every changed field. fields: {"col":["Label","type"]}; type 'long' / 'lines' just say updated
create function private.diff_log(p_job uuid, p_quote uuid, p_kind text, p_prefix text, o jsonb, n jsonb, fields jsonb) returns void language plpgsql security definer set search_path='' as $$
declare k text; lbl text; t text; msg text;
begin
  for k in select jsonb_object_keys(fields) loop
    if (o->k) is distinct from (n->k) then
      lbl := fields->k->>0; t := fields->k->>1;
      if t='long' then msg := lbl||' updated';
      elsif t='lines' then msg := lbl||' updated (total now '||private.money((select coalesce(sum(coalesce((l->>'qty')::numeric,0)*coalesce((l->>'cost')::numeric,0)),0) from jsonb_array_elements(coalesce(n->k,'[]'::jsonb)) l))||')';
      else msg := lbl||' changed from '||private.fmt(o->k,t)||' to '||private.fmt(n->k,t);
      end if;
      perform private.log(p_job,p_quote,p_kind,coalesce(p_prefix,'')||msg);
    end if;
  end loop;
end $$;

-- jobs: every field
create or replace function private.trg_jobs() returns trigger language plpgsql security definer set search_path='' as $$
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
    '{"title":["Job title","text"],"customer_id":["Customer","customer"],"site":["Site","text"],"order_no":["Order no.","text"],"due":["Target date","date"],"sale":["Sale price","money"],"est_mat":["Estimated materials","money"],"est_lab":["Estimated labour","money"],"description":["Description","long"]}'::jsonb);
  return new;
end $$;

-- quotes
create or replace function private.trg_quotes() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then perform private.log(null,new.id,'Quote','Quote '||new.no||' created'); return new; end if;
  if new.status is distinct from old.status then perform private.log(null,new.id,'Status','Quote status changed from '||old.status||' to '||new.status); end if;
  if new.job_id is not null and old.job_id is null then perform private.log(null,new.id,'Quote','Quote accepted, job '||coalesce((select no from public.jobs where id=new.job_id),'')||' created'); end if;
  perform private.diff_log(null,new.id,'Quote details',null,to_jsonb(old),to_jsonb(new),
    '{"title":["Quote title","text"],"customer_id":["Customer","customer"],"site":["Site","text"],"date":["Quote date","date"],"markup":["Markup %","num"],"price":["Fixed price","money"],"lines":["Quote lines","lines"],"notes":["Notes","long"]}'::jsonb);
  return new;
end $$;

-- visits
create or replace function private.trg_visits() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end; d text;
begin
  d := to_char(r.date,'Dy DD Mon')||coalesce(' '||r.start_time,'')||coalesce('–'||r.end_time,'');
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Visit','Visit booked: '||private.eng_name(r.engineer_id)||', '||d);
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Visit','Visit removed: '||private.eng_name(r.engineer_id)||', '||d);
  else
    if new.report is distinct from old.report then
      perform private.log(r.job_id,null,'Visit notes',(case when new.report is null then 'Visit notes cleared' when old.report is null then 'Visit notes added' else 'Visit notes updated' end)||' for '||to_char(r.date,'Dy DD Mon'));
    end if;
    perform private.diff_log(r.job_id,null,'Visit','Visit '||to_char(old.date,'Dy DD Mon')||': ',to_jsonb(old),to_jsonb(new),
      '{"engineer_id":["Engineer","engineer"],"date":["Date","date"],"start_time":["Start","text"],"end_time":["Finish","text"],"notes":["Notes for engineer","long"],"job_id":["Job","text"]}'::jsonb);
  end if;
  return r;
end $$;

-- timesheets
create or replace function private.trg_timesheets() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
begin
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Time',private.eng_name(r.engineer_id)||' logged '||to_char(r.hours,'FM990.00')||' hrs for '||to_char(r.date,'Dy DD Mon'));
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Time','Time entry removed: '||private.eng_name(r.engineer_id)||', '||to_char(r.hours,'FM990.00')||' hrs, '||to_char(r.date,'Dy DD Mon'));
  else perform private.diff_log(r.job_id,null,'Time','Time entry ('||private.eng_name(old.engineer_id)||', '||to_char(old.date,'Dy DD Mon')||'): ',to_jsonb(old),to_jsonb(new),
      '{"engineer_id":["Engineer","engineer"],"date":["Date","date"],"hours":["Hours","num"],"rate":["Hourly cost","money"],"notes":["Work done","long"]}'::jsonb);
  end if;
  return r;
end $$;

-- costs
create or replace function private.trg_costs() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
begin
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Materials',r.kind||' cost added: '||private.money(r.amount)||coalesce(' ('||r.supplier||')',''));
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Materials',r.kind||' cost removed: '||private.money(r.amount)||coalesce(' ('||r.supplier||')',''));
  else perform private.diff_log(r.job_id,null,'Materials',old.kind||' cost: ',to_jsonb(old),to_jsonb(new),
      '{"kind":["Type","text"],"date":["Date","date"],"supplier":["Supplier","text"],"ref":["Reference","text"],"amount":["Amount","money"],"description":["Description","text"]}'::jsonb);
  end if;
  return r;
end $$;

-- invoices
drop trigger log_invoices on public.invoices;
create or replace function private.trg_invoices() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
begin
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Invoice','Invoice '||r.no||' raised: '||private.money(r.net)||' + VAT');
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Invoice','Invoice '||r.no||' deleted ('||private.money(r.net)||')');
  else
    if new.status is distinct from old.status then perform private.log(r.job_id,null,'Invoice','Invoice '||r.no||' marked '||new.status); end if;
    perform private.diff_log(r.job_id,null,'Invoice','Invoice '||r.no||': ',to_jsonb(old),to_jsonb(new),
      '{"net":["Amount","money"],"vat":["VAT %","num"],"date":["Date","date"],"terms":["Terms (days)","num"],"description":["Description","long"],"paid_date":["Paid date","date"]}'::jsonb);
  end if;
  return r;
end $$;
create trigger log_invoices after insert or update or delete on public.invoices for each row execute function private.trg_invoices();

-- purchase orders
drop trigger log_pos on public.purchase_orders;
create or replace function private.trg_pos() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
  tot numeric := (select coalesce(sum(coalesce((l->>'qty')::numeric,0)*coalesce((l->>'cost')::numeric,0)),0) from jsonb_array_elements(r.lines) l);
  j uuid := r.job_id; q uuid := case when r.job_id is null then r.quote_id end;
begin
  if tg_op='INSERT' then perform private.log(j,q,'Purchase order',r.no||' raised: '||r.supplier||', '||private.money(tot)); return r; end if;
  if tg_op='DELETE' then perform private.log(j,q,'Purchase order',r.no||' deleted ('||r.supplier||', '||private.money(tot)||')'); return r; end if;
  if new.status is distinct from old.status then perform private.log(j,q,'Purchase order',r.no||' marked '||new.status); end if;
  if new.sent_at is not null and old.sent_at is null then perform private.log(j,q,'Purchase order',r.no||' sent to supplier'); end if;
  if new.job_id is distinct from old.job_id then
    if new.job_id is not null then perform private.log(new.job_id,null,'Purchase order',r.no||' linked to this job ('||private.money(tot)||')'); end if;
    if old.job_id is not null then perform private.log(old.job_id,null,'Purchase order',r.no||' unlinked from this job'); end if;
  end if;
  perform private.diff_log(j,q,'Purchase order',r.no||': ',to_jsonb(old),to_jsonb(new),
    '{"supplier":["Supplier","text"],"supplier_email":["Supplier email","text"],"supplier_ref":["Supplier ref","text"],"date":["Order date","date"],"required_by":["Required by","date"],"deliver_to":["Delivery address","long"],"lines":["Items","lines"],"notes":["Notes","long"]}'::jsonb);
  return r;
end $$;
create trigger log_pos after insert or update or delete on public.purchase_orders for each row execute function private.trg_pos();

-- sign-offs
drop trigger log_signoffs on public.signoffs;
create or replace function private.trg_signoffs() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' then
    perform private.log(new.job_id,null,'Signature','Engineer signature captured ('||coalesce(new.engineer_name,'')||')');
    if new.customer_unavailable then perform private.log(new.job_id,null,'Signature','Customer not available to sign: '||coalesce(new.unavailable_reason,''));
    else perform private.log(new.job_id,null,'Signature','Customer signature captured ('||coalesce(new.customer_name,'')||')'); end if;
    if new.summary is not null then perform private.log(new.job_id,null,'Job sheet','Completion notes added'); end if;
  elsif tg_op='DELETE' then perform private.log(old.job_id,null,'Job sheet','Sign-off removed');
  else
    if new.sent_at is not null and old.sent_at is null then perform private.log(new.job_id,null,'Job sheet','Job sheet marked as sent to customer'); end if;
    if new.summary is distinct from old.summary then perform private.log(new.job_id,null,'Job sheet','Completion notes updated'); end if;
  end if;
  return case when tg_op='DELETE' then old else new end;
end $$;
create trigger log_signoffs after insert or update or delete on public.signoffs for each row execute function private.trg_signoffs();

-- photos
drop trigger log_photos on public.job_photos;
create or replace function private.trg_photos() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end;
begin
  perform private.log(r.job_id,null,'Photo',(case when tg_op='DELETE' then 'Photo deleted' else 'Photo added' end)||coalesce(' for visit '||(select to_char(date,'Dy DD Mon') from public.visits where id=r.visit_id),''));
  return r;
end $$;
create trigger log_photos after insert or delete on public.job_photos for each row execute function private.trg_photos();

-- attachments
drop trigger log_attachments on public.attachments;
create or replace function private.trg_attachments() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end; j uuid; q uuid; pono text; verb text := case when tg_op='DELETE' then 'deleted' else 'added' end;
begin
  if r.po_id is not null then
    select job_id, case when job_id is null then quote_id end, no into j,q,pono from public.purchase_orders where id=r.po_id;
    perform private.log(j,q,'File','Receipt '||verb||' on '||coalesce(pono,'PO')||': '||r.name);
  else perform private.log(r.job_id,case when r.job_id is null then r.quote_id end,'File','File '||verb||': '||r.name); end if;
  return r;
end $$;
create trigger log_attachments after insert or delete on public.attachments for each row execute function private.trg_attachments();

-- things that only happen in the browser (printing, opening emails)
create function public.log_event(p_job uuid, p_quote uuid, p_kind text, p_message text) returns void language plpgsql security definer set search_path='' as $$
begin
  if p_kind not in ('Job sheet','Purchase order','Email','Print') then raise exception 'Not allowed'; end if;
  if not (private.is_office() or (p_quote is null and p_job in (select private.my_job_ids()))) then raise exception 'Not allowed'; end if;
  perform private.log(p_job,p_quote,p_kind,left(p_message,300));
end $$;
revoke execute on function public.log_event(uuid,uuid,text,text) from public, anon;
grant execute on function public.log_event(uuid,uuid,text,text) to authenticated;
revoke execute on all functions in schema private from public, anon;
grant execute on function private.is_office(), private.my_engineer_id(), private.my_job_ids() to authenticated;
