-- visit reports written by engineers
alter table public.visits add column report text, add column report_at timestamptz;

-- photos (files live in the private job-photos bucket under <job_id>/...)
create table public.job_photos(
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs on delete cascade,
  visit_id uuid references public.visits on delete set null,
  path text not null unique, caption text,
  engineer_id uuid references public.engineers on delete set null,
  uploaded_by uuid default auth.uid(),
  created_at timestamptz not null default now());
create index on public.job_photos(job_id); create index on public.job_photos(visit_id); create index on public.job_photos(engineer_id);

-- completion sign-off
create table public.signoffs(
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs on delete cascade,
  summary text,
  customer_name text,
  customer_signature text,
  customer_unavailable boolean not null default false,
  unavailable_reason text,
  engineer_id uuid references public.engineers on delete set null,
  engineer_name text,
  engineer_signature text,
  signed_at timestamptz not null default now(),
  signed_by uuid default auth.uid(),
  sent_at timestamptz,
  created_at timestamptz not null default now());
create index on public.signoffs(job_id); create index on public.signoffs(engineer_id);

alter table public.job_photos enable row level security;
alter table public.signoffs enable row level security;

create policy office_all on public.job_photos for all to authenticated using ((select private.is_office())) with check ((select private.is_office()));
create policy eng_read on public.job_photos for select to authenticated using (job_id in (select private.my_job_ids()));
create policy eng_insert on public.job_photos for insert to authenticated with check (job_id in (select private.my_job_ids()) and uploaded_by = (select auth.uid()) and engineer_id = (select private.my_engineer_id()));
create policy eng_delete on public.job_photos for delete to authenticated using (uploaded_by = (select auth.uid()) and job_id in (select private.my_job_ids()));

create policy office_all on public.signoffs for all to authenticated using ((select private.is_office())) with check ((select private.is_office()));
create policy eng_read on public.signoffs for select to authenticated using (job_id in (select private.my_job_ids()));

-- storage bucket + rules
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('job-photos','job-photos',false,8388608,array['image/jpeg','image/png','image/webp']);

create policy "job photos read" on storage.objects for select to authenticated
  using (bucket_id='job-photos' and ((select private.is_office()) or (storage.foldername(name))[1] in (select id::text from private.my_job_ids())));
create policy "job photos upload" on storage.objects for insert to authenticated
  with check (bucket_id='job-photos' and ((select private.is_office()) or (storage.foldername(name))[1] in (select id::text from private.my_job_ids())));
create policy "job photos delete" on storage.objects for delete to authenticated
  using (bucket_id='job-photos' and ((select private.is_office()) or owner_id = (select auth.uid())::text));

-- engineer writes their own visit report
create function public.engineer_visit_report(p_visit uuid, p_report text) returns void language plpgsql security definer set search_path='' as $$
begin
  update public.visits set report=nullif(trim(p_report),''), report_at=now()
   where id=p_visit and engineer_id=(select private.my_engineer_id());
  if not found then raise exception 'You can only add notes to your own visits'; end if;
end $$;

-- everything an engineer on the job needs for the summary / job sheet (no prices)
create function public.job_sheet_visits(p_job uuid) returns table(id uuid, date date, start_time text, end_time text, notes text, report text, engineer_id uuid, engineer_name text)
language sql stable security definer set search_path='' as $$
  select v.id,v.date,v.start_time,v.end_time,v.notes,v.report,v.engineer_id,e.name
  from public.visits v left join public.engineers e on e.id=v.engineer_id
  where v.job_id=p_job and ((select private.is_office()) or p_job in (select private.my_job_ids()))
  order by v.date, v.start_time $$;

-- engineer completes the job with signatures (atomic)
create function public.engineer_complete_job(p_job uuid, p_summary text, p_customer_name text, p_customer_signature text, p_customer_unavailable boolean, p_unavailable_reason text, p_engineer_signature text)
returns uuid language plpgsql security definer set search_path='' as $$
declare eid uuid := private.my_engineer_id(); sid uuid;
begin
  if eid is null or not exists(select 1 from public.jobs where id=p_job and eid=any(team)) then raise exception 'You are not assigned to this job'; end if;
  if coalesce(p_engineer_signature,'') not like 'data:image/png;base64,%' then raise exception 'Engineer signature is missing'; end if;
  if not coalesce(p_customer_unavailable,false) then
    if coalesce(p_customer_signature,'') not like 'data:image/png;base64,%' then raise exception 'Customer signature is missing'; end if;
    if coalesce(trim(p_customer_name),'')='' then raise exception 'Enter the customer''s name'; end if;
  elsif coalesce(trim(p_unavailable_reason),'')='' then raise exception 'Say why the customer could not sign';
  end if;
  if length(coalesce(p_customer_signature,''))>400000 or length(p_engineer_signature)>400000 then raise exception 'Signature image too large'; end if;
  insert into public.signoffs(job_id,summary,customer_name,customer_signature,customer_unavailable,unavailable_reason,engineer_id,engineer_name,engineer_signature)
  values (p_job,nullif(trim(p_summary),''),nullif(trim(p_customer_name),''),case when p_customer_unavailable then null else p_customer_signature end,coalesce(p_customer_unavailable,false),nullif(trim(p_unavailable_reason),''),eid,(select name from public.engineers where id=eid),p_engineer_signature)
  returning id into sid;
  update public.jobs set status='Complete' where id=p_job;
  return sid;
end $$;

-- Complete now goes through sign-off for engineers
create or replace function public.engineer_set_status(p_job uuid, p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
  if p_status not in ('In progress','On hold') then raise exception 'Use Complete & sign off to finish a job'; end if;
  update public.jobs set status=p_status where id=p_job and (select private.my_engineer_id())=any(team);
  if not found then raise exception 'You are not assigned to this job'; end if;
end $$;

revoke execute on function public.engineer_visit_report(uuid,text), public.job_sheet_visits(uuid), public.engineer_complete_job(uuid,text,text,text,boolean,text,text) from public, anon;
grant execute on function public.engineer_visit_report(uuid,text), public.job_sheet_visits(uuid), public.engineer_complete_job(uuid,text,text,text,boolean,text,text) to authenticated;

alter publication supabase_realtime add table public.job_photos, public.signoffs;

