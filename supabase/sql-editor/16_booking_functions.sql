-- Create booking validation and trigger.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create or replace function public.validate_booking()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    room_capacity integer;
    room_is_active boolean;
    policy_config jsonb;
    open_time time;
    close_time time;
    max_days integer;
begin
    if tg_op = 'UPDATE'
       and new.room_name is not distinct from old.room_name
       and new.start_date is not distinct from old.start_date
       and new.end_date is not distinct from old.end_date
       and new.start_time is not distinct from old.start_time
       and new.end_time is not distinct from old.end_time
       and new.participants is not distinct from old.participants
       and new.status <> 'Disetujui' then
        return new;
    end if;

    select capacity, is_active
    into room_capacity, room_is_active
    from public.rooms
    where name = new.room_name
    for update;

    if not found or not room_is_active then
        raise exception 'Ruangan tidak tersedia.';
    end if;

    select config into policy_config from public.app_policies where id = 1;
    open_time := coalesce((policy_config ->> 'jamBuka')::time, time '08:00');
    close_time := coalesce((policy_config ->> 'jamTutup')::time, time '16:00');
    max_days := coalesce((policy_config ->> 'maksBooking')::integer, 3);

    if new.start_date < (now() at time zone 'Asia/Jakarta')::date + 1 then
        raise exception 'Booking harus diajukan minimal satu hari sebelumnya.';
    end if;
    if new.start_time < open_time or new.end_time > close_time then
        raise exception 'Jadwal berada di luar jam layanan.';
    end if;
    if new.participants > room_capacity then
        raise exception 'Jumlah peserta melebihi kapasitas ruangan.';
    end if;
    if public.business_days_inclusive(new.start_date, new.end_date) > max_days then
        raise exception 'Durasi booking melebihi batas hari kerja.';
    end if;
    if public.business_days_inclusive(new.start_date, new.start_date) = 0
       or public.business_days_inclusive(new.end_date, new.end_date) = 0 then
        raise exception 'Tanggal booking harus jatuh pada hari kerja.';
    end if;

    if new.status = 'Disetujui' and exists (
        select 1
        from public.bookings existing
        where existing.room_name = new.room_name
          and existing.status = 'Disetujui'
          and existing.id is distinct from new.id
          and new.start_date <= existing.end_date
          and new.end_date >= existing.start_date
          and new.start_time < existing.end_time
          and new.end_time > existing.start_time
    ) then
        raise exception 'Jadwal bentrok dengan booking yang sudah disetujui.';
    end if;

    return new;
end;
$$;

drop trigger if exists bookings_validate on public.bookings;
create trigger bookings_validate
    before insert or update on public.bookings
    for each row execute function public.validate_booking();
