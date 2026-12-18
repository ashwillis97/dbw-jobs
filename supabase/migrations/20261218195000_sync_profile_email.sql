-- Keep profiles.email in step when a login's email changes
create or replace function private.sync_profile_email() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.email is distinct from old.email and new.email is not null then
    update public.profiles set email=lower(new.email) where user_id=new.id;
  end if;
  return new;
end $$;
drop trigger if exists sync_profile_email on auth.users;
create trigger sync_profile_email after update of email on auth.users for each row execute function private.sync_profile_email();
revoke execute on function private.sync_profile_email() from public, anon, authenticated;
