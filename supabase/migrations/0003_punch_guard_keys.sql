-- The app stores punch times as data.in / data.out (not clockIn/clockOut).
-- Check those keys, and refuse an employee's record without a punch-in time.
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

