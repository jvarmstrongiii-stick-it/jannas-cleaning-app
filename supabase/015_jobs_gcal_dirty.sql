-- 015 (r47): two-way Google Calendar sync.
-- Applied live 2026-12-17 via MCP (migration "jobs_gcal_dirty").
-- A job edited in the app while no Google token is available is flagged
-- here and pushed to Google at the start of the next Sync (before pulling,
-- so the app edit isn't overwritten by the stale Google copy).
alter table public.jobs add column if not exists gcal_dirty boolean not null default false;
comment on column public.jobs.gcal_dirty is 'App-side edit not yet pushed to Google Calendar (pushed on next Sync).';
