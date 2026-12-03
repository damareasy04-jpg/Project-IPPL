-- Create loan validation and request functions.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create or replace function public.guard_request_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if (select auth.uid()) = old.borrower_id and not public.is_admin() then
        if old.status <> 'Menunggu Persetujuan'
           or new.status <> 'Dibatalkan'
           or (to_jsonb(new) - 'status' - 'updated_at')
              is distinct from (to_jsonb(old) - 'status' - 'updated_at') then
            raise exception 'User hanya dapat membatalkan permintaan yang masih menunggu persetujuan.';
        end if;
    end if;
    return new;
end;
$$;

drop trigger if exists loan_requests_guard_update on public.loan_requests;
create trigger loan_requests_guard_update
    before update on public.loan_requests
    for each row execute function public.guard_request_update();

drop trigger if exists bookings_guard_update on public.bookings;
create trigger bookings_guard_update
    before update on public.bookings
    for each row execute function public.guard_request_update();

create or replace function public.business_days_inclusive(first_date date, last_date date)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::integer
    from generate_series(first_date, last_date, interval '1 day') as calendar_day
    where extract(isodow from calendar_day) between 1 and 5
      and to_char(calendar_day::date, 'YYYY-MM-DD') not in (
          select jsonb_array_elements_text(coalesce(config -> 'libur', '[]'::jsonb))
          from public.app_policies
          where id = 1
      );
$$;
revoke all on function public.business_days_inclusive(date, date) from public, anon;

create or replace function public.create_loan_request(
    p_purpose_type text,
    p_purpose text,
    p_pickup_date date,
    p_pickup_time time,
    p_due_date date,
    p_due_time time,
    p_items jsonb,
    p_attachment_path text default null
)
returns table (request_id uuid, reference_code text)
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    actor_role text;
    actor_status text;
    policy_config jsonb;
    open_time time;
    close_time time;
    request_cutoff time;
    max_general_days integer;
    max_high_value_days integer;
    max_thesis_days integer;
    max_active_types integer;
    high_value_threshold numeric;
    requested_count integer;
    distinct_count integer;
    active_type_count integer;
    new_type_count integer;
    item_row record;
    available_quantity integer;
    has_high_value boolean;
    local_today date := (now() at time zone 'Asia/Jakarta')::date;
    local_time time := (now() at time zone 'Asia/Jakarta')::time;
    created_request public.loan_requests%rowtype;
begin
    if actor_id is null then
        raise exception 'Silakan masuk terlebih dahulu.';
    end if;

    select role, status into actor_role, actor_status
    from public.profiles where id = actor_id
    for update;
    if not found or actor_role <> 'Mahasiswa' or actor_status <> 'Aktif' then
        raise exception 'Akun ini tidak dapat mengajukan peminjaman.';
    end if;
    if exists (
        select 1 from public.fines f
        where f.borrower_id = actor_id
          and f.status in ('Berjalan', 'Belum Dibayar', 'Menunggu Verifikasi')
          and f.amount > 0
    ) then
        raise exception 'Selesaikan tanggungan denda sebelum mengajukan peminjaman.';
    end if;

    if p_purpose_type not in ('Mata Kuliah / Praktikum', 'Proyek Akhir / Skripsi', 'Penelitian Dosen')
       or nullif(trim(p_purpose), '') is null then
        raise exception 'Tujuan peminjaman tidak valid.';
    end if;
    if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
        raise exception 'Pilih setidaknya satu alat.';
    end if;
    if exists (
        select 1
        from jsonb_array_elements(p_items) as requested(value)
        where jsonb_typeof(value -> 'quantity') <> 'number'
           or coalesce(value ->> 'quantity', '') !~ '^[1-9][0-9]*$'
           or nullif(value ->> 'asset_id', '') is null
    ) then
        raise exception 'Daftar alat atau jumlah tidak valid.';
    end if;

    select count(*)::integer, count(distinct value ->> 'asset_id')::integer
    into requested_count, distinct_count
    from jsonb_array_elements(p_items) as requested(value);
    if requested_count <> distinct_count then
        raise exception 'Alat yang sama tidak boleh muncul lebih dari sekali.';
    end if;

    select config into policy_config from public.app_policies where id = 1;
    open_time := coalesce((policy_config ->> 'jamBuka')::time, time '08:00');
    close_time := coalesce((policy_config ->> 'jamTutup')::time, time '16:00');
    request_cutoff := coalesce((policy_config ->> 'batasAjuan')::time, time '15:00');
    max_general_days := coalesce((policy_config ->> 'durasiUmum')::integer, 3);
    max_high_value_days := coalesce((policy_config ->> 'durasiTinggi')::integer, 1);
    max_thesis_days := coalesce((policy_config ->> 'durasiTA')::integer, 14);
    max_active_types := coalesce((policy_config ->> 'maksMhs')::integer, 3);
    high_value_threshold := coalesce((policy_config ->> 'ambangTinggi')::numeric, 5000000);

    if p_pickup_date <= local_today or p_due_date < p_pickup_date then
        raise exception 'Tanggal pengambilan atau pengembalian tidak valid.';
    end if;
    if p_due_date = p_pickup_date and p_due_time <= p_pickup_time then
        raise exception 'Jam pengembalian harus setelah jam pengambilan.';
    end if;
    if p_pickup_date = local_today + 1 and local_time > request_cutoff then
        raise exception 'Pengajuan untuk besok sudah melewati batas waktu.';
    end if;
    if public.business_days_inclusive(p_pickup_date, p_pickup_date) = 0
       or public.business_days_inclusive(p_due_date, p_due_date) = 0 then
        raise exception 'Tanggal peminjaman harus berada pada hari kerja.';
    end if;
    if p_pickup_time < open_time or p_pickup_time > close_time
       or p_due_time < open_time or p_due_time > close_time then
        raise exception 'Jam pengambilan dan pengembalian harus berada dalam jam layanan.';
    end if;
    if p_purpose_type = 'Proyek Akhir / Skripsi'
       and nullif(trim(coalesce(p_attachment_path, '')), '') is null then
        raise exception 'Surat pengantar proyek akhir wajib dilampirkan.';
    end if;

    perform a.id
    from public.assets a
    join (
        select distinct value ->> 'asset_id' as asset_id
        from jsonb_array_elements(p_items) as requested(value)
    ) requested on requested.asset_id = a.id
    order by a.id
    for update of a;

    if (select count(*) from public.assets a
        where a.id in (
            select value ->> 'asset_id'
            from jsonb_array_elements(p_items) as requested(value)
        )) <> distinct_count then
        raise exception 'Satu atau lebih alat tidak ditemukan.';
    end if;

    select coalesce(bool_or(a.price >= high_value_threshold), false)
    into has_high_value
    from public.assets a
    where a.id in (
        select value ->> 'asset_id'
        from jsonb_array_elements(p_items) as requested(value)
    );

    if has_high_value then
        if public.business_days_inclusive(p_pickup_date, p_due_date) > max_high_value_days then
            raise exception 'Durasi alat bernilai tinggi melebihi batas.';
        end if;
    elsif p_purpose_type = 'Proyek Akhir / Skripsi' then
        if p_due_date - p_pickup_date + 1 > max_thesis_days then
            raise exception 'Durasi proyek akhir melebihi batas.';
        end if;
    elsif public.business_days_inclusive(p_pickup_date, p_due_date) > max_general_days then
        raise exception 'Durasi peminjaman melebihi batas.';
    end if;

    select count(distinct li.asset_id)::integer
    into active_type_count
    from public.loan_requests l
    join public.loan_items li on li.loan_id = l.id
    where l.borrower_id = actor_id
      and l.status in ('Menunggu Persetujuan', 'Siap Diambil', 'Dipinjam', 'Terlambat')
      and li.quantity > li.returned_quantity;

    select count(distinct requested.value ->> 'asset_id')::integer
    into new_type_count
    from jsonb_array_elements(p_items) as requested(value)
    where not exists (
        select 1
        from public.loan_requests l
        join public.loan_items li on li.loan_id = l.id
        where l.borrower_id = actor_id
          and l.status in ('Menunggu Persetujuan', 'Siap Diambil', 'Dipinjam', 'Terlambat')
          and li.quantity > li.returned_quantity
          and li.asset_id = requested.value ->> 'asset_id'
    );
    if active_type_count + new_type_count > max_active_types then
        raise exception 'Batas jenis alat aktif terlampaui.';
    end if;

    for item_row in
        select requested.asset_id, requested.quantity
        from jsonb_to_recordset(p_items) as requested(asset_id text, quantity integer)
        order by requested.asset_id
    loop
        select a.total - a.damaged - a.lost
            - coalesce(sum(case when l.id is not null then li.quantity - li.returned_quantity else 0 end), 0)::integer
        into available_quantity
        from public.assets a
        left join public.loan_items li on li.asset_id = a.id
        left join public.loan_requests l
            on l.id = li.loan_id
           and l.status in ('Menunggu Persetujuan', 'Siap Diambil', 'Dipinjam', 'Terlambat')
        where a.id = item_row.asset_id
        group by a.id;

        if item_row.quantity > available_quantity then
            raise exception 'Stok alat % tidak mencukupi.', item_row.asset_id;
        end if;
    end loop;

    insert into public.loan_requests (
        borrower_id, purpose_type, purpose, pickup_date, pickup_time, due_date, due_time, attachment_path
    )
    values (
        actor_id, p_purpose_type, trim(p_purpose), p_pickup_date, p_pickup_time, p_due_date, p_due_time,
        nullif(trim(coalesce(p_attachment_path, '')), '')
    )
    returning * into created_request;

    insert into public.loan_items (loan_id, asset_id, name_snapshot, quantity)
    select created_request.id, a.id, a.name, requested.quantity
    from jsonb_to_recordset(p_items) as requested(asset_id text, quantity integer)
    join public.assets a on a.id = requested.asset_id;

    return query select created_request.id, created_request.reference_code;
end;
$$;

revoke all on function public.create_loan_request(text, text, date, time, date, time, jsonb, text) from public, anon;
grant execute on function public.create_loan_request(text, text, date, time, date, time, jsonb, text) to authenticated;
