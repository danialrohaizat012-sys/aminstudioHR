-- Nightly backups: a private bucket that only managers can read (the backup
-- Edge Function writes with the service role), and the scheduler.
-- The schedule itself is created by supabase/deploy.sh, because it needs the
-- project URL and the BACKUP_KEY secret (kept in Vault as hr_backup_key).
create extension if not exists pg_cron;
create extension if not exists pg_net;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('backups', 'backups', false, 52428800, array['application/gzip'])
on conflict (id) do update set public = false;

drop policy if exists hr_backups_read on storage.objects;
create policy hr_backups_read on storage.objects for select to authenticated
  using (bucket_id = 'backups' and public.hr_is_admin());
