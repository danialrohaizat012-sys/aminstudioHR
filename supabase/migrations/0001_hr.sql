-- Amin Studio HR: database for the shared (multi-device) version.
--
-- Each table keeps the app's record as `data` (jsonb) and copies the fields
-- that security rules and queries need into real columns. Row Level
-- Security decides who sees what:
--   * a manager (employees.is_admin) sees and changes everything;
--   * an employee sees their own records, colleagues' names and leave dates,
--     company settings and announcements, and never anyone else's pay.
-- PIN hashes live in pin_auth, which no client can read (no policies); only
-- the pin-login Edge Function (service role) uses it.

-- ---------------------------------------------------------------- tables
create table if not exists public.employees (
  id text primary key,
  auth_user_id uuid unique references auth.users (id) on delete set null,
  name text not null,
  is_admin boolean not null default false,
  active boolean not null default true,
  branch_id text not null default '',
  data jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.pin_auth (
  emp_id text primary key references public.employees (id) on delete cascade,
  salt text,
  hash text,
  failed int not null default 0,
  locked_until timestamptz
);

create table if not exists public.requests (
  id text primary key,
  emp_id text not null,
  kind text not null,
  status text not null,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create index if not exists requests_emp on public.requests (emp_id);

create table if not exists public.attendance (
  id text primary key, -- '<empId>_<yyyy-mm-dd>'
  emp_id text not null,
  date date not null,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create index if not exists attendance_emp_date on public.attendance (emp_id, date);

create table if not exists public.announcements (
  id text primary key,
  branch_id text,
  data jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.payruns (
  month text primary key, -- yyyy-mm
  data jsonb not null,    -- run details without the lines
  updated_at timestamptz not null default now()
);

create table if not exists public.payslips (
  id text primary key,    -- '<yyyy-mm>_<empId>'
  month text not null,
  emp_id text not null,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create index if not exists payslips_emp on public.payslips (emp_id);

create table if not exists public.adjustments (
  id text primary key,    -- '<yyyy-mm>_<empId>'
  data jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.roster (
  id text primary key,    -- '<empId>_<yyyy-mm-dd>'
  emp_id text not null,
  shift text not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.jobs (
  id text primary key,
  staff text[] not null default '{}',
  data jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.settings (
  id int primary key default 1 check (id = 1),
  data jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.audit (
  id text primary key,
  at timestamptz not null default now(),
  data jsonb not null
);

-- ---------------------------------------------------------------- helpers
-- The signed-in employee and whether they are a manager. SECURITY DEFINER
-- so policies can call them without recursing into employees' own policy.
create or replace function public.hr_me() returns text
language sql stable security definer set search_path = public as $$
  select id from employees where auth_user_id = auth.uid() and active
$$;

create or replace function public.hr_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from employees where auth_user_id = auth.uid() and active), false)
$$;

create or replace function public.hr_my_branch() returns text
language sql stable security definer set search_path = public as $$
  select branch_id from employees where auth_user_id = auth.uid() and active
$$;

-- Server clock, so phones with a wrong clock still punch correctly.
create or replace function public.server_now() returns timestamptz
language sql stable as $$ select now() $$;

-- Names for the sign-in screen (before anyone is signed in): no pay, IC or
-- contact details.
create or replace function public.login_directory() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'company', coalesce((select data->>'name' from settings where id = 1), ''),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'name', e.name, 'isAdmin', e.is_admin,
        'hasPin', exists (select 1 from pin_auth p where p.emp_id = e.id and p.hash is not null))
        order by e.name)
      from employees e where e.active), '[]'::jsonb))
$$;

-- Colleagues as employees see them: name, role, branch, photo. No pay,
-- IC, bank or tax details.
create or replace function public.staff_directory() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when hr_me() is null then '[]'::jsonb else coalesce(jsonb_agg(
    case when e.id = hr_me() or hr_is_admin() then e.data
    else jsonb_build_object(
      'id', e.id, 'name', e.name, 'position', e.data->>'position', 'dept', e.data->>'dept',
      'joinDate', e.data->>'joinDate', 'isAdmin', e.is_admin, 'active', e.active,
      'branchId', e.branch_id, 'photo', e.data->>'photo')
    end), '[]'::jsonb) end
  from employees e
$$;

-- Everyone's leave dates for the team calendar (no reasons or notes).
create or replace function public.team_leave() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when hr_me() is null then '[]'::jsonb else coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'kind', 'leave', 'empId', r.emp_id, 'status', r.status,
    'createdAt', r.data->>'createdAt', 'leaveType', r.data->>'leaveType',
    'from', r.data->>'from', 'to', r.data->>'to', 'days', r.data->'days', 'halfDay', r.data->>'halfDay')), '[]'::jsonb) end
  from requests r where r.kind = 'leave' and r.status <> 'rejected'
$$;

-- An employee's own profile changes: photo and privacy consent only.
create or replace function public.update_my_profile(p_photo text, p_consent_at text) returns void
language plpgsql security definer set search_path = public as $$
declare me text := hr_me();
begin
  if me is null then raise exception 'not signed in'; end if;
  update employees set
    data = data || jsonb_build_object('photo', p_photo)
                || case when p_consent_at is null then '{}'::jsonb else jsonb_build_object('consentAt', p_consent_at) end,
    updated_at = now()
  where id = me;
end $$;

grant execute on function public.login_directory() to anon, authenticated;
grant execute on function public.staff_directory(), public.team_leave(), public.server_now(),
  public.update_my_profile(text, text), public.hr_me(), public.hr_is_admin(), public.hr_my_branch() to authenticated;
revoke execute on function public.staff_directory(), public.team_leave(), public.update_my_profile(text, text) from public, anon;

-- ---------------------------------------------------------------- punch guard
-- Employees may only record their own punch at the current Malaysia time
-- (±5 minutes), may not change a punch once made, and may not edit HR
-- corrections. Managers are not restricted.
create or replace function public.attendance_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  me text := hr_me();
  myt timestamp := now() at time zone 'Asia/Kuala_Lumpur';
  t_in timestamp;
  t_out timestamp;
begin
  if hr_is_admin() or auth.uid() is null then return new; end if; -- managers, service role
  if me is null or new.emp_id <> me or new.id <> new.emp_id || '_' || to_char(new.date, 'YYYY-MM-DD') then
    raise exception 'Rekod kehadiran bukan milik anda.';
  end if;
  if new.data->>'editedBy' is not null and (tg_op = 'INSERT' or old.data->>'editedBy' is distinct from new.data->>'editedBy') then
    raise exception 'Hanya pengurus boleh membetulkan kehadiran.';
  end if;
  if tg_op = 'INSERT' then
    if new.date <> myt::date then raise exception 'Punch hanya untuk hari ini.'; end if;
    if new.data->>'in' is null then raise exception 'Masa punch masuk diperlukan.'; end if;
    t_in := new.date + (new.data->>'in')::time;
    if abs(extract(epoch from t_in - myt)) > 300 then raise exception 'Masa punch masuk tidak sepadan dengan masa pelayan.'; end if;
    if new.data->>'out' is not null then raise exception 'Punch keluar tidak boleh direkod bersama punch masuk.'; end if;
  else
    if old.data->>'in' is distinct from new.data->>'in' or old.data->'inMark' is distinct from new.data->'inMark' then
      raise exception 'Punch masuk tidak boleh diubah.';
    end if;
    if old.data->>'out' is not null and (old.data->>'out' is distinct from new.data->>'out'
        or old.data->'outMark' is distinct from new.data->'outMark') then
      raise exception 'Punch keluar tidak boleh diubah.';
    end if;
    if old.data->>'out' is null and new.data->>'out' is not null then
      -- Punch out today, or after midnight for a shift that started yesterday.
      t_out := myt::date + (new.data->>'out')::time;
      if abs(extract(epoch from t_out - myt)) > 300 or new.date < myt::date - 1 then
        raise exception 'Masa punch keluar tidak sepadan dengan masa pelayan.';
      end if;
    end if;
  end if;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists attendance_guard on public.attendance;
create trigger attendance_guard before insert or update on public.attendance
  for each row execute function public.attendance_guard();

-- Employees create requests only for themselves and only as pending.
create or replace function public.requests_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if hr_is_admin() or auth.uid() is null then new.updated_at := now(); return new; end if;
  if new.emp_id <> hr_me() or new.status <> 'pending' or new.data->>'empId' <> new.emp_id
     or new.data->>'status' <> 'pending' or new.kind <> new.data->>'kind' then
    raise exception 'Permohonan tidak sah.';
  end if;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists requests_guard on public.requests;
create trigger requests_guard before insert or update on public.requests
  for each row execute function public.requests_guard();

-- ---------------------------------------------------------------- policies
alter table public.employees enable row level security;
alter table public.pin_auth enable row level security;
alter table public.requests enable row level security;
alter table public.attendance enable row level security;
alter table public.announcements enable row level security;
alter table public.payruns enable row level security;
alter table public.payslips enable row level security;
alter table public.adjustments enable row level security;
alter table public.roster enable row level security;
alter table public.jobs enable row level security;
alter table public.settings enable row level security;
alter table public.audit enable row level security;

do $$
declare t text;
begin
  -- Drop and recreate so the migration can be re-run.
  for t in select tablename from pg_policies where schemaname = 'public' loop null; end loop;
  execute (select coalesce(string_agg(format('drop policy if exists %I on public.%I;', policyname, tablename), ' '), '')
           from pg_policies where schemaname = 'public');
end $$;

-- Managers: everything, on every table except pin_auth.
create policy admin_all on public.employees for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.requests for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.attendance for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.announcements for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.payruns for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.payslips for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.adjustments for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.roster for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.jobs for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.settings for all to authenticated using (hr_is_admin()) with check (hr_is_admin());
create policy admin_all on public.audit for all to authenticated using (hr_is_admin()) with check (hr_is_admin());

-- Employees.
create policy own_row on public.employees for select to authenticated using (id = hr_me());
create policy own_select on public.requests for select to authenticated using (emp_id = hr_me());
create policy own_insert on public.requests for insert to authenticated with check (emp_id = hr_me() and status = 'pending');
create policy own_withdraw on public.requests for delete to authenticated using (emp_id = hr_me() and status = 'pending');
create policy own_select on public.attendance for select to authenticated using (emp_id = hr_me());
create policy own_insert on public.attendance for insert to authenticated with check (emp_id = hr_me());
create policy own_update on public.attendance for update to authenticated using (emp_id = hr_me()) with check (emp_id = hr_me());
create policy read_mine on public.announcements for select to authenticated
  using (hr_me() is not null and (branch_id is null or branch_id = hr_my_branch()));
create policy own_select on public.payslips for select to authenticated using (emp_id = hr_me());
create policy read_month on public.payruns for select to authenticated
  using (exists (select 1 from public.payslips s where s.month = payruns.month and s.emp_id = hr_me()));
create policy read_all on public.roster for select to authenticated using (hr_me() is not null);
create policy own_jobs on public.jobs for select to authenticated using (hr_me() = any (staff));
create policy read_all on public.settings for select to authenticated using (hr_me() is not null);

-- ---------------------------------------------------------------- realtime
do $$
declare t text;
begin
  foreach t in array array['employees','requests','attendance','announcements','payruns','payslips',
                           'adjustments','roster','jobs','settings'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------- storage
-- Selfies, receipts and profile photos: '<empId>/...'; company stamp and
-- signature: 'company/...'.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('files', 'files', false, 2097152, array['image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = 2097152, allowed_mime_types = array['image/jpeg', 'image/png'];

drop policy if exists hr_files_read on storage.objects;
drop policy if exists hr_files_insert on storage.objects;
drop policy if exists hr_files_update on storage.objects;
drop policy if exists hr_files_delete on storage.objects;

create policy hr_files_read on storage.objects for select to authenticated using (
  bucket_id = 'files' and (public.hr_is_admin() or (storage.foldername(name))[1] = public.hr_me()
    or ((storage.foldername(name))[1] = 'company' and public.hr_me() is not null)));
create policy hr_files_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'files' and (public.hr_is_admin() or (storage.foldername(name))[1] = public.hr_me()));
create policy hr_files_update on storage.objects for update to authenticated using (
  bucket_id = 'files' and (public.hr_is_admin() or (storage.foldername(name))[1] = public.hr_me()));
create policy hr_files_delete on storage.objects for delete to authenticated using (
  bucket_id = 'files' and public.hr_is_admin());
