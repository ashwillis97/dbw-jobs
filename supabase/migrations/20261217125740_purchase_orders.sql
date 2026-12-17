create sequence public.po_no_seq;
create table public.purchase_orders(
  id uuid primary key default gen_random_uuid(),
  no text unique,
  supplier text not null,
  supplier_email text,
  supplier_ref text,
  job_id uuid references public.jobs on delete set null,
  quote_id uuid references public.quotes on delete set null,
  date date not null default current_date,
  required_by date,
  deliver_to text,
  status text not null default 'Draft',
  lines jsonb not null default '[]',
  notes text,
  sent_at timestamptz,
  sample boolean not null default false,
  created_at timestamptz not null default now());
create index on public.purchase_orders(job_id); create index on public.purchase_orders(quote_id);
alter table public.purchase_orders enable row level security;
create policy office_all on public.purchase_orders for all to authenticated using ((select private.is_office())) with check ((select private.is_office()));

create or replace function public.set_doc_no() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.no is null or new.no = '' then
    if tg_table_name='jobs' then new.no := 'J-'||lpad(nextval('public.job_no_seq')::text,4,'0');
    elsif tg_table_name='quotes' then new.no := 'Q-'||lpad(nextval('public.quote_no_seq')::text,4,'0');
    elsif tg_table_name='purchase_orders' then new.no := 'PO-'||lpad(nextval('public.po_no_seq')::text,4,'0');
    else new.no := 'INV-'||lpad(nextval('public.invoice_no_seq')::text,4,'0'); end if;
  end if;
  return new;
end $$;
create trigger purchase_orders_no before insert on public.purchase_orders for each row execute function public.set_doc_no();

-- receipts / supplier invoices on POs (office only: engineers only ever see attachments with a job_id)
alter table public.attachments add column po_id uuid references public.purchase_orders on delete set null;
create index on public.attachments(po_id);

alter publication supabase_realtime add table public.purchase_orders;
