create table public.attachments(
  id uuid primary key default gen_random_uuid(),
  quote_id uuid references public.quotes on delete set null,
  job_id uuid references public.jobs on delete set null,
  path text not null unique,
  name text not null,
  mime text,
  size bigint,
  uploaded_by uuid default auth.uid(),
  created_at timestamptz not null default now());
create index on public.attachments(quote_id); create index on public.attachments(job_id);
alter table public.attachments enable row level security;
create policy office_all on public.attachments for all to authenticated using ((select private.is_office())) with check ((select private.is_office()));
create policy eng_read on public.attachments for select to authenticated using (job_id in (select j from private.my_job_ids() as j));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('attachments','attachments',false,26214400,array[
 'image/jpeg','image/png','image/webp','image/heic','image/heif','image/gif',
 'application/pdf',
 'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document',
 'application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
 'text/csv']);

create policy "attachments office all" on storage.objects for all to authenticated
  using (bucket_id='attachments' and (select private.is_office()))
  with check (bucket_id='attachments' and (select private.is_office()));
create policy "attachments engineer read" on storage.objects for select to authenticated
  using (bucket_id='attachments' and exists(select 1 from public.attachments a where a.path = storage.objects.name and a.job_id in (select j from private.my_job_ids() as j)));

alter publication supabase_realtime add table public.attachments;
