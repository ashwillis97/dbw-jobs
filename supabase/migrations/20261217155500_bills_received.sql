-- Bills received from subcontractors and suppliers (office only)
create table public.bills(
  id uuid primary key default gen_random_uuid(),
  supplier text not null,
  supplier_ref text,
  kind text not null default 'Subcontractor',
  job_id uuid references public.jobs on delete set null,
  po_id uuid references public.purchase_orders on delete set null,
  date date not null default current_date,
  due_date date,
  net numeric not null default 0,
  vat numeric not null default 20,
  status text not null default 'Unpaid',
  paid_date date,
  notes text,
  sample boolean not null default false,
  created_at timestamptz not null default now());
create index on public.bills(job_id); create index on public.bills(po_id);
alter table public.bills enable row level security;
create policy office_all on public.bills for all to authenticated using ((select private.is_office())) with check ((select private.is_office()));

alter table public.attachments add column bill_id uuid references public.bills on delete set null;
create index on public.attachments(bill_id);

create function private.trg_bills() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end; lbl text;
begin
  lbl := 'Bill from '||r.supplier||coalesce(' ('||r.supplier_ref||')','');
  if tg_op='INSERT' then perform private.log(r.job_id,null,'Bill',lbl||' received: '||private.money(r.net)||' + VAT'||coalesce(' against '||(select no from public.purchase_orders where id=r.po_id),''));
  elsif tg_op='DELETE' then perform private.log(r.job_id,null,'Bill',lbl||' deleted ('||private.money(r.net)||')');
  else
    if new.status is distinct from old.status then perform private.log(r.job_id,null,'Bill',lbl||' marked '||new.status); end if;
    if new.job_id is distinct from old.job_id then
      if new.job_id is not null then perform private.log(new.job_id,null,'Bill',lbl||' linked to this job ('||private.money(new.net)||')'); end if;
      if old.job_id is not null then perform private.log(old.job_id,null,'Bill',lbl||' unlinked from this job'); end if;
    end if;
    perform private.diff_log(r.job_id,null,'Bill',lbl||': ',to_jsonb(old),to_jsonb(new),
      '{"supplier":["From","text"],"supplier_ref":["Their invoice no.","text"],"kind":["Type","text"],"date":["Date","date"],"due_date":["Due date","date"],"net":["Amount","money"],"vat":["VAT %","num"],"notes":["Notes","long"]}'::jsonb);
  end if;
  return r;
end $$;
create trigger log_bills after insert or update or delete on public.bills for each row execute function private.trg_bills();

create or replace function private.trg_attachments() returns trigger language plpgsql security definer set search_path='' as $$
declare r record := case when tg_op='DELETE' then old else new end; j uuid; q uuid; pono text; verb text := case when tg_op='DELETE' then 'deleted' else 'added' end;
begin
  if r.po_id is not null then
    select job_id, case when job_id is null then quote_id end, no into j,q,pono from public.purchase_orders where id=r.po_id;
    perform private.log(j,q,'File','Receipt '||verb||' on '||coalesce(pono,'PO')||': '||r.name);
  elsif r.bill_id is not null then
    perform private.log((select job_id from public.bills where id=r.bill_id),null,'File','Bill copy '||verb||': '||r.name);
  else perform private.log(r.job_id,case when r.job_id is null then r.quote_id end,'File','File '||verb||': '||r.name); end if;
  return r;
end $$;

revoke execute on all functions in schema private from public, anon;
grant execute on function private.is_office(), private.my_engineer_id(), private.my_job_ids() to authenticated;
alter publication supabase_realtime add table public.bills;
