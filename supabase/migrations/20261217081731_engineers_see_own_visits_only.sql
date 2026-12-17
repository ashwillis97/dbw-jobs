drop policy visits_read on public.visits;
create policy visits_read on public.visits for select to authenticated
  using ((select private.is_office()) or engineer_id = (select private.my_engineer_id()));
