-- Engineers can read a price-free history of jobs they're assigned to
create function public.engineer_job_history(p_job uuid)
returns table(id uuid, kind text, message text, actor_name text, source text, created_at timestamptz)
language sql stable security definer set search_path='' as $$
  select a.id,a.kind,a.message,a.actor_name,a.source,a.created_at
  from public.activity a
  where a.job_id=p_job
    and p_job in (select j from private.my_job_ids() as j)
    and a.kind in ('Job','Status','Engineers','Visit','Visit notes','Time','Photo','Signature','Job sheet','Print','File','Job details')
    and a.message !~ '£'
    and a.message !~* '^(receipt|bill)'
    and a.message !~* '(sale price|estimated (materials|labour)|PO-|purchase order)'
  order by a.created_at desc
  limit 500 $$;
revoke execute on function public.engineer_job_history(uuid) from public, anon;
grant execute on function public.engineer_job_history(uuid) to authenticated;
