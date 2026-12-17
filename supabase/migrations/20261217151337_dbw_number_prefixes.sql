alter table public.settings add column job_prefix text not null default 'DBW-', add column po_prefix text not null default 'DBW/PO-';
update public.settings set job_prefix='DBW-', po_prefix='DBW/PO-' where id='main';

create or replace function public.set_doc_no() returns trigger language plpgsql security definer set search_path='' as $$
declare jp text; pp text;
begin
  if new.no is null or new.no = '' then
    select job_prefix, po_prefix into jp, pp from public.settings where id='main';
    if tg_table_name='jobs' then new.no := coalesce(jp,'J-')||lpad(nextval('public.job_no_seq')::text,4,'0');
    elsif tg_table_name='quotes' then new.no := 'Q-'||lpad(nextval('public.quote_no_seq')::text,4,'0');
    elsif tg_table_name='purchase_orders' then new.no := coalesce(pp,'PO-')||lpad(nextval('public.po_no_seq')::text,4,'0');
    else new.no := 'INV-'||lpad(nextval('public.invoice_no_seq')::text,4,'0'); end if;
  end if;
  return new;
end $$;

-- renumber what already exists, keeping the number part
update public.jobs set no = 'DBW-'||regexp_replace(no,'^\D+','') where no like 'J-%';
update public.purchase_orders set no = 'DBW/PO-'||regexp_replace(no,'^\D+','') where no like 'PO-%';
