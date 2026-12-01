-- New Supabase projects do not expose SQL-created tables to the API roles.
-- Signed-in users get table access (Row Level Security then decides which
-- rows); the anonymous role gets none; PIN hashes are for the service role
-- (Edge Function) only.
grant usage on schema public to anon, authenticated, service_role;

grant select, insert, update, delete on
  public.employees, public.requests, public.attendance, public.announcements, public.payruns,
  public.payslips, public.adjustments, public.roster, public.jobs, public.settings, public.audit
  to authenticated, service_role;

revoke all on public.pin_auth from anon, authenticated;
grant select, insert, update, delete on public.pin_auth to service_role;

revoke all on
  public.employees, public.requests, public.attendance, public.announcements, public.payruns,
  public.payslips, public.adjustments, public.roster, public.jobs, public.settings, public.audit
  from anon;

grant execute on function public.login_directory() to anon, authenticated;
grant execute on function public.staff_directory(), public.team_leave(), public.server_now(),
  public.update_my_profile(text, text), public.hr_me(), public.hr_is_admin(), public.hr_my_branch()
  to authenticated, service_role;
