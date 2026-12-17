drop policy "job photos read" on storage.objects;
drop policy "job photos upload" on storage.objects;
create policy "job photos read" on storage.objects for select to authenticated
  using (bucket_id='job-photos' and ((select private.is_office()) or (storage.foldername(name))[1] in (select j::text from private.my_job_ids() as j)));
create policy "job photos upload" on storage.objects for insert to authenticated
  with check (bucket_id='job-photos' and ((select private.is_office()) or (storage.foldername(name))[1] in (select j::text from private.my_job_ids() as j)));
