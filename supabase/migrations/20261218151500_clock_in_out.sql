-- Clock in / clock out on timesheets, with history entries
alter table public.timesheets add column clock_in timestamptz, add column clock_out timestamptz, add column break_mins integer not null default 0;
create index on public.timesheets(engineer_id) where clock_in is not null and clock_out is null;
-- private.trg_timesheets updated to log "clocked in at" / "clocked out at ... hrs" (see database)
