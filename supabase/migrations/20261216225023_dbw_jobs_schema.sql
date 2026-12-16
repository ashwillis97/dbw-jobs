-- DBW Jobs schema
create table public.engineers(
  id uuid primary key default gen_random_uuid(),
  name text not null, trade text, rate numeric not null default 0, charge numeric not null default 0,
  active boolean not null default true, sample boolean not null default false, created_at timestamptz not null default now());

create table public.profiles(
  user_id uuid primary key references auth.users on delete cascade,
  email text, name text,
  role text not null check (role in ('office','engineer')),
  engineer_id uuid references public.engineers on delete set null,
  created_at timestamptz not null default now());

create table public.customers(
  id uuid primary key default gen_random_uuid(),
  name text not null, contact text, phone text, email text, address text, notes text,
  sample boolean not null default false, created_at timestamptz not null default now());

create sequence public.job_no_seq; create sequence public.quote_no_seq; create sequence public.invoice_no_seq;

create table public.jobs(
  id uuid primary key default gen_random_uuid(),
  no text unique, title text not null, customer_id uuid references public.customers on delete restrict,
  site text, status text not null default 'Pending', order_no text, due date,
  sale numeric not null default 0, est_mat numeric not null default 0, est_lab numeric not null default 0,
  description text, team uuid[] not null default '{}', quote_id uuid, created date not null default current_date,
  sample boolean not null default false, created_at timestamptz not null default now());

create table public.quotes(
  id uuid primary key default gen_random_uuid(),
  no text unique, title text, customer_id uuid references public.customers on delete restrict,
  site text, date date not null default current_date, status text not null default 'Draft',
  markup numeric not null default 0, price numeric not null default 0, lines jsonb not null default '[]',
  notes text, job_id uuid references public.jobs on delete set null,
  sample boolean not null default false, created_at timestamptz not null default now());
alter table public.jobs add constraint jobs_quote_fk foreign key (quote_id) references public.quotes on delete set null;

create table public.visits(
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs on delete cascade,
  engineer_id uuid references public.engineers on delete set null,
  date date not null, start_time text, end_time text, notes text,
  sample boolean not null default false, created_at timestamptz not null default now());

create table public.timesheets(
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs on delete cascade,
  engineer_id uuid references public.engineers on delete set null,
  date date not null, hours numeric not null default 0, rate numeric not null default 0, notes text,
  created_by uuid default auth.uid(),
  sample boolean not null default false, created_at timestamptz not null default now());

create table public.costs(
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs on delete cascade,
  kind text not null default 'Materials', date date not null default current_date,
  supplier text, ref text, amount numeric not null default 0, description text,
  sample boolean not null default false, created_at timestamptz not null default now());

create table public.invoices(
  id uuid primary key default gen_random_uuid(),
  no text unique, job_id uuid not null references public.jobs on delete restrict,
  date date not null default current_date, status text not null default 'Draft',
  net numeric not null default 0, vat numeric not null default 20, terms int not null default 30,
  description text, paid_date date,
  sample boolean not null default false, created_at timestamptz not null default now());

create table public.settings(
  id text primary key default 'main', company text not null default 'DBW Contracting Ltd',
  markup numeric not null default 25, vat numeric not null default 20, terms int not null default 30);
insert into public.settings(id) values ('main');

create index on public.visits(job_id); create index on public.visits(engineer_id); create index on public.visits(date);
create index on public.timesheets(job_id); create index on public.timesheets(engineer_id);
create index on public.costs(job_id); create index on public.invoices(job_id);
create index on public.jobs(customer_id); create index on public.jobs using gin(team);
create index on public.quotes(customer_id); create index on public.quotes(job_id); create index on public.jobs(quote_id);
create index on public.profiles(engineer_id);

-- helpers
create function public.is_office() returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.profiles where user_id=(select auth.uid()) and role='office') $$;
create function public.my_engineer_id() returns uuid language sql stable security definer set search_path='' as $$
  select engineer_id from public.profiles where user_id=(select auth.uid()) $$;
create function public.my_job_ids() returns setof uuid language sql stable security definer set search_path='' as $$
  select j.id from public.jobs j where (select public.my_engineer_id()) = any(j.team) $$;

-- document numbers
create function public.set_doc_no() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.no is null or new.no = '' then
    if tg_table_name='jobs' then new.no := 'J-'||lpad(nextval('public.job_no_seq')::text,4,'0');
    elsif tg_table_name='quotes' then new.no := 'Q-'||lpad(nextval('public.quote_no_seq')::text,4,'0');
    else new.no := 'INV-'||lpad(nextval('public.invoice_no_seq')::text,4,'0'); end if;
  end if;
  return new;
end $$;
create trigger jobs_no before insert on public.jobs for each row execute function public.set_doc_no();
create trigger quotes_no before insert on public.quotes for each row execute function public.set_doc_no();
create trigger invoices_no before insert on public.invoices for each row execute function public.set_doc_no();

-- labour rate comes from the engineer, server-side
create function public.set_ts_rate() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if tg_op='INSERT' or new.engineer_id is distinct from old.engineer_id then
    new.rate := coalesce((select e.rate from public.engineers e where e.id=new.engineer_id),0);
  elsif not public.is_office() then
    new.rate := old.rate;
  end if;
  return new;
end $$;
create trigger timesheets_rate before insert or update on public.timesheets for each row execute function public.set_ts_rate();

-- RLS
alter table public.engineers enable row level security;
alter table public.profiles enable row level security;
alter table public.customers enable row level security;
alter table public.jobs enable row level security;
alter table public.quotes enable row level security;
alter table public.visits enable row level security;
alter table public.timesheets enable row level security;
alter table public.costs enable row level security;
alter table public.invoices enable row level security;
alter table public.settings enable row level security;

create policy office_all on public.engineers for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy office_all on public.customers for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy office_all on public.jobs for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy office_all on public.quotes for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy office_all on public.costs for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy office_all on public.invoices for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy office_all on public.settings for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));

create policy profiles_read on public.profiles for select to authenticated using (user_id=(select auth.uid()) or (select public.is_office()));
create policy profiles_office_write on public.profiles for all to authenticated using ((select public.is_office())) with check ((select public.is_office()));

create policy visits_read on public.visits for select to authenticated using ((select public.is_office()) or job_id in (select public.my_job_ids()));
create policy visits_office_insert on public.visits for insert to authenticated with check ((select public.is_office()));
create policy visits_office_update on public.visits for update to authenticated using ((select public.is_office())) with check ((select public.is_office()));
create policy visits_office_delete on public.visits for delete to authenticated using ((select public.is_office()));

create policy ts_read on public.timesheets for select to authenticated using ((select public.is_office()) or engineer_id=(select public.my_engineer_id()));
create policy ts_insert on public.timesheets for insert to authenticated with check ((select public.is_office()) or (engineer_id=(select public.my_engineer_id()) and job_id in (select public.my_job_ids())));
create policy ts_update on public.timesheets for update to authenticated using ((select public.is_office()) or engineer_id=(select public.my_engineer_id())) with check ((select public.is_office()) or (engineer_id=(select public.my_engineer_id()) and job_id in (select public.my_job_ids())));
create policy ts_delete on public.timesheets for delete to authenticated using ((select public.is_office()) or engineer_id=(select public.my_engineer_id()));

-- engineer-safe reads (no prices)
create function public.engineer_jobs() returns table(id uuid, no text, title text, status text, site text, description text, due date, order_no text, team uuid[], customer_name text, customer_contact text, customer_phone text, customer_address text)
language sql stable security definer set search_path='' as $$
  select j.id,j.no,j.title,j.status,j.site,j.description,j.due,j.order_no,j.team,c.name,c.contact,c.phone,c.address
  from public.jobs j left join public.customers c on c.id=j.customer_id
  where (select public.my_engineer_id()) = any(j.team) $$;
create function public.staff_names() returns table(id uuid, name text) language sql stable security definer set search_path='' as $$
  select e.id,e.name from public.engineers e where exists(select 1 from public.profiles p where p.user_id=(select auth.uid())) $$;
create function public.engineer_set_status(p_job uuid, p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
  if p_status not in ('In progress','On hold','Complete') then raise exception 'That status can only be set by the office'; end if;
  update public.jobs set status=p_status where id=p_job and (select public.my_engineer_id())=any(team);
  if not found then raise exception 'You are not assigned to this job'; end if;
end $$;

revoke execute on function public.is_office(), public.my_engineer_id(), public.my_job_ids(), public.engineer_jobs(), public.staff_names(), public.engineer_set_status(uuid,text) from public, anon;
grant execute on function public.is_office(), public.my_engineer_id(), public.my_job_ids(), public.engineer_jobs(), public.staff_names(), public.engineer_set_status(uuid,text) to authenticated;
revoke execute on function public.set_doc_no(), public.set_ts_rate() from public, anon, authenticated;

alter publication supabase_realtime add table public.engineers, public.customers, public.jobs, public.quotes, public.visits, public.timesheets, public.costs, public.invoices, public.settings, public.profiles;

