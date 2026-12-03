-- KOMPAS Lab: initial Supabase schema.
-- Confirm the demo policy values with the laboratory before production use.

create table if not exists public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    nim text not null unique check (nim ~ '^[0-9]{8,20}$'),
    name text not null,
    email text not null unique,
    role text not null default 'Mahasiswa' check (role in ('Mahasiswa', 'Admin')),
    status text not null default 'Aktif'
        check (status in ('Aktif', 'Menunggu Verifikasi', 'Nonaktif', 'Dibekukan', 'Blacklist')),
    program_study text not null default '',
    phone text not null default '',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.assets (
    id text primary key,
    name text not null,
    category text not null default '',
    location text not null default '',
    total integer not null default 0 check (total >= 0),
    damaged integer not null default 0 check (damaged >= 0),
    lost integer not null default 0 check (lost >= 0),
    price numeric(14, 2) not null default 0 check (price >= 0),
    status text not null default 'Tersedia',
    details jsonb not null default '{}'::jsonb,
    is_deleted boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (damaged + lost <= total)
);

create table if not exists public.rooms (
    name text primary key,
    capacity integer not null check (capacity > 0),
    is_active boolean not null default true,
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.app_policies (
    id smallint primary key default 1 check (id = 1),
    config jsonb not null default '{}'::jsonb,
    updated_by uuid references public.profiles(id),
    updated_at timestamptz not null default now()
);

insert into public.app_policies (id, config)
values (1, '{
    "durasiUmum": 3,
    "durasiTinggi": 1,
    "durasiTA": 14,
    "maksMhs": 3,
    "dendaHari": 5000,
    "dendaMaks": 100000,
    "jamBuka": "08:00",
    "jamTutup": "16:00",
    "batasAjuan": "15:00",
    "ambangTinggi": 5000000,
    "maksBooking": 3,
    "libur": []
}'::jsonb)
on conflict (id) do nothing;

insert into public.rooms (name, capacity)
values
    ('Lab Pemrograman', 40),
    ('Lab Jaringan', 30),
    ('Lab Komputasi', 20),
    ('Lab IoT', 25),
    ('Ruang Admin', 1)
on conflict (name) do nothing;

create sequence if not exists public.loan_reference_seq;
create sequence if not exists public.booking_reference_seq;

create table if not exists public.loan_requests (
    id uuid primary key default gen_random_uuid(),
    reference_code text not null unique default
        ('TRX-' || lpad(nextval('public.loan_reference_seq')::text, 3, '0')),
    borrower_id uuid not null references public.profiles(id),
    purpose_type text not null,
    purpose text not null,
    pickup_date date not null,
    pickup_time time not null,
    due_date date not null,
    due_time time not null,
    status text not null default 'Menunggu Persetujuan'
        check (status in ('Menunggu Persetujuan', 'Siap Diambil', 'Dipinjam', 'Terlambat', 'Menunggu Cek', 'Selesai', 'Ditolak', 'Dibatalkan')),
    rejection_reason text,
    attachment_path text,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (due_date >= pickup_date)
);

create table if not exists public.loan_items (
    id uuid primary key default gen_random_uuid(),
    loan_id uuid not null references public.loan_requests(id) on delete cascade,
    asset_id text not null references public.assets(id),
    name_snapshot text not null,
    quantity integer not null check (quantity > 0),
    returned_quantity integer not null default 0 check (returned_quantity >= 0),
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    check (returned_quantity <= quantity),
    unique (loan_id, asset_id)
);

create table if not exists public.return_requests (
    id uuid primary key default gen_random_uuid(),
    loan_id uuid not null references public.loan_requests(id),
    borrower_id uuid not null references public.profiles(id),
    status text not null default 'Menunggu Cek'
        check (status in ('Menunggu Cek', 'Selesai', 'Ditolak')),
    note text not null default '',
    reviewed_by uuid references public.profiles(id),
    reviewed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.return_items (
    id uuid primary key default gen_random_uuid(),
    return_request_id uuid not null references public.return_requests(id) on delete cascade,
    loan_item_id uuid not null references public.loan_items(id),
    quantity integer not null check (quantity > 0),
    condition text not null default '',
    note text not null default '',
    created_at timestamptz not null default now()
);

create table if not exists public.bookings (
    id uuid primary key default gen_random_uuid(),
    reference_code text not null unique default
        ('BKG-' || lpad(nextval('public.booking_reference_seq')::text, 3, '0')),
    borrower_id uuid not null references public.profiles(id),
    room_name text not null references public.rooms(name),
    start_date date not null,
    end_date date not null,
    start_time time not null,
    end_time time not null,
    participants integer not null check (participants > 0),
    person_in_charge text not null,
    contact text not null,
    purpose text not null,
    status text not null default 'Menunggu Persetujuan'
        check (status in ('Menunggu Persetujuan', 'Disetujui', 'Ditolak', 'Dibatalkan', 'Selesai', 'Tidak Digunakan')),
    rejection_reason text,
    reviewed_by uuid references public.profiles(id),
    reviewed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (end_date >= start_date),
    check (end_time > start_time)
);

create table if not exists public.fines (
    id uuid primary key default gen_random_uuid(),
    reference_code text not null unique,
    loan_id uuid not null references public.loan_requests(id),
    borrower_id uuid not null references public.profiles(id),
    amount numeric(14, 2) not null check (amount >= 0),
    reason text not null,
    due_date date,
    status text not null default 'Belum Dibayar'
        check (status in ('Berjalan', 'Belum Dibayar', 'Menunggu Verifikasi', 'Lunas', 'Dibebaskan', 'Ditolak')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.fine_payments (
    id uuid primary key default gen_random_uuid(),
    fine_id uuid not null references public.fines(id),
    borrower_id uuid not null references public.profiles(id),
    amount numeric(14, 2) not null check (amount > 0),
    proof_path text,
    status text not null default 'Menunggu Verifikasi'
        check (status in ('Menunggu Verifikasi', 'Disetujui', 'Ditolak')),
    rejection_reason text,
    reviewed_by uuid references public.profiles(id),
    reviewed_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    recipient_id uuid references public.profiles(id),
    recipient_role text not null check (recipient_role in ('Mahasiswa', 'Admin')),
    title text not null,
    description text not null default '',
    view_key text not null default 'dashboard',
    data jsonb not null default '{}'::jsonb,
    read_at timestamptz,
    created_at timestamptz not null default now(),
    check ((recipient_role = 'Admin' and recipient_id is null) or recipient_id is not null)
);

create table if not exists public.audit_events (
    id uuid primary key default gen_random_uuid(),
    actor_id uuid references public.profiles(id),
    action text not null,
    table_name text not null,
    record_id text,
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.profiles
        where id = (select auth.uid())
          and role = 'Admin'
          and status = 'Aktif'
    );
$$;

revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

create or replace function public.create_profile_for_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    profile_nim text := new.raw_user_meta_data ->> 'nim';
    profile_name text := new.raw_user_meta_data ->> 'name';
begin
    if profile_nim is null or profile_nim !~ '^[0-9]{8,20}$' then
        raise exception 'NPM/NIP harus berisi 8 sampai 20 digit.';
    end if;

    insert into public.profiles (id, nim, name, email, role, status, program_study, phone)
    values (
        new.id,
        profile_nim,
        coalesce(nullif(trim(profile_name), ''), new.email),
        new.email,
        'Mahasiswa',
        'Aktif',
        coalesce(new.raw_user_meta_data ->> 'program_study', ''),
        coalesce(new.raw_user_meta_data ->> 'phone', '')
    );

    return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
    after insert on auth.users
    for each row execute function public.create_profile_for_new_auth_user();

create or replace function public.guard_profile_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if (select auth.uid()) = old.id and not public.is_admin()
       and (new.nim is distinct from old.nim
            or new.email is distinct from old.email
            or new.role is distinct from old.role
            or new.status is distinct from old.status) then
        raise exception 'User tidak dapat mengubah identitas atau perannya sendiri.';
    end if;
    return new;
end;
$$;

create trigger profiles_guard_update
    before update on public.profiles
    for each row execute function public.guard_profile_update();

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

create trigger loan_requests_guard_update
    before update on public.loan_requests
    for each row execute function public.guard_request_update();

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

create trigger bookings_validate
    before insert or update on public.bookings
    for each row execute function public.validate_booking();

create or replace function public.write_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    row_data jsonb;
begin
    if tg_op = 'DELETE' then
        row_data := to_jsonb(old);
    else
        row_data := to_jsonb(new);
    end if;

    insert into public.audit_events (actor_id, action, table_name, record_id, details)
    values (
        (select auth.uid()),
        tg_op,
        tg_table_name,
        coalesce(row_data ->> 'id', row_data ->> 'reference_code', row_data ->> 'name'),
        row_data
    );

    if tg_op = 'DELETE' then return old; end if;
    return new;
end;
$$;

create or replace function public.notify_request_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    request_code text;
    user_id uuid;
    new_status text;
    notification_title text;
    notification_description text;
    target_view text;
begin
    request_code := coalesce(new.reference_code, new.id::text);
    user_id := new.borrower_id;
    new_status := new.status;
    target_view := case when tg_table_name = 'bookings' then 'bookings' else 'loans' end;

    if tg_op = 'INSERT' then
        notification_title := case when tg_table_name = 'bookings' then 'Booking ruang baru' else 'Pengajuan peminjaman baru' end;
        notification_description := 'Permintaan ' || request_code || ' menunggu persetujuan.';
        insert into public.notifications (recipient_role, title, description, view_key, data)
        values ('Admin', notification_title, notification_description, target_view, jsonb_build_object('request_id', new.id));
    elsif old.status is distinct from new.status then
        notification_title := case when tg_table_name = 'bookings' then 'Status booking diperbarui' else 'Status peminjaman diperbarui' end;
        notification_description := request_code || ' berubah menjadi ' || new_status || '.';
        insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
        values (user_id, 'Mahasiswa', notification_title, notification_description, target_view, jsonb_build_object('request_id', new.id, 'status', new_status));
    end if;

    return new;
end;
$$;

create trigger loan_requests_notify_change
    after insert or update of status on public.loan_requests
    for each row execute function public.notify_request_change();

create trigger bookings_notify_change
    after insert or update of status on public.bookings
    for each row execute function public.notify_request_change();

alter table public.profiles enable row level security;
alter table public.assets enable row level security;
alter table public.rooms enable row level security;
alter table public.app_policies enable row level security;
alter table public.loan_requests enable row level security;
alter table public.loan_items enable row level security;
alter table public.return_requests enable row level security;
alter table public.return_items enable row level security;
alter table public.bookings enable row level security;
alter table public.fines enable row level security;
alter table public.fine_payments enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_events enable row level security;

create policy "profiles_select_owner_or_admin" on public.profiles
    for select to authenticated
    using (id = (select auth.uid()) or (select public.is_admin()));
create policy "profiles_update_owner_or_admin" on public.profiles
    for update to authenticated
    using (id = (select auth.uid()) or (select public.is_admin()))
    with check (id = (select auth.uid()) or (select public.is_admin()));

create policy "assets_read_authenticated" on public.assets
    for select to authenticated using (true);
create policy "assets_admin_manage" on public.assets
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "rooms_read_authenticated" on public.rooms
    for select to authenticated using (true);
create policy "rooms_admin_manage" on public.rooms
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "policies_read_authenticated" on public.app_policies
    for select to authenticated using (true);
create policy "policies_admin_manage" on public.app_policies
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "loan_requests_read_owner_or_admin" on public.loan_requests
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
create policy "loan_requests_cancel_own_pending" on public.loan_requests
    for update to authenticated
    using (borrower_id = (select auth.uid()) and status = 'Menunggu Persetujuan')
    with check (borrower_id = (select auth.uid()) and status = 'Dibatalkan');
create policy "loan_requests_admin_manage" on public.loan_requests
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "loan_items_read_owner_or_admin" on public.loan_items
    for select to authenticated
    using (
        exists (select 1 from public.loan_requests l where l.id = loan_id and l.borrower_id = (select auth.uid()))
        or (select public.is_admin())
    );
create policy "loan_items_admin_manage" on public.loan_items
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "returns_read_owner_or_admin" on public.return_requests
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
create policy "returns_create_for_self" on public.return_requests
    for insert to authenticated
    with check (
        borrower_id = (select auth.uid())
        and status = 'Menunggu Cek'
        and exists (
            select 1
            from public.loan_requests l
            join public.profiles p on p.id = l.borrower_id
            where l.id = loan_id
              and l.borrower_id = (select auth.uid())
              and l.status in ('Dipinjam', 'Terlambat')
              and p.role = 'Mahasiswa'
              and p.status = 'Aktif'
        )
    );
create policy "returns_admin_manage" on public.return_requests
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "return_items_read_owner_or_admin" on public.return_items
    for select to authenticated
    using (
        exists (select 1 from public.return_requests r where r.id = return_request_id and r.borrower_id = (select auth.uid()))
        or (select public.is_admin())
    );
create policy "return_items_create_on_own_return" on public.return_items
    for insert to authenticated
    with check (
        exists (
            select 1
            from public.return_requests r
            join public.loan_items li on li.loan_id = r.loan_id
            join public.profiles p on p.id = r.borrower_id
            where r.id = return_request_id
              and li.id = loan_item_id
              and r.borrower_id = (select auth.uid())
              and r.status = 'Menunggu Cek'
              and p.status = 'Aktif'
              and return_items.quantity <= li.quantity - li.returned_quantity
        )
    );
create policy "return_items_admin_manage" on public.return_items
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "bookings_read_owner_or_admin" on public.bookings
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
create policy "bookings_create_for_self" on public.bookings
    for insert to authenticated
    with check (
        borrower_id = (select auth.uid())
        and status = 'Menunggu Persetujuan'
        and exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid()) and p.role = 'Mahasiswa' and p.status = 'Aktif'
        )
    );
create policy "bookings_cancel_own_pending" on public.bookings
    for update to authenticated
    using (borrower_id = (select auth.uid()) and status = 'Menunggu Persetujuan')
    with check (borrower_id = (select auth.uid()) and status = 'Dibatalkan');
create policy "bookings_admin_manage" on public.bookings
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "fines_read_owner_or_admin" on public.fines
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
create policy "fines_admin_manage" on public.fines
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "payments_read_owner_or_admin" on public.fine_payments
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));
create policy "payments_create_for_self" on public.fine_payments
    for insert to authenticated
    with check (
        borrower_id = (select auth.uid())
        and status = 'Menunggu Verifikasi'
        and exists (select 1 from public.fines f where f.id = fine_id and f.borrower_id = (select auth.uid()))
    );
create policy "payments_admin_manage" on public.fine_payments
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

create policy "notifications_read_recipient_or_admin" on public.notifications
    for select to authenticated
    using (
        recipient_id = (select auth.uid())
        or (recipient_role = 'Admin' and (select public.is_admin()))
    );
create policy "notifications_mark_own_read" on public.notifications
    for update to authenticated
    using (recipient_id = (select auth.uid()))
    with check (recipient_id = (select auth.uid()));
create policy "notifications_admin_mark_read" on public.notifications
    for update to authenticated
    using (recipient_role = 'Admin' and (select public.is_admin()))
    with check (recipient_role = 'Admin' and (select public.is_admin()));

create policy "audit_events_admin_read" on public.audit_events
    for select to authenticated
    using ((select public.is_admin()));

grant select, update on public.profiles to authenticated;
grant select, update on public.profiles to service_role;
grant select, insert, update, delete on public.assets, public.rooms, public.app_policies to authenticated;
grant select, update, delete on public.loan_requests, public.loan_items to authenticated;
grant select, insert, update, delete on public.return_requests, public.return_items to authenticated;
grant select, insert, update, delete on public.bookings to authenticated;
grant select, insert, update, delete on public.fines, public.fine_payments to authenticated;
grant select on public.notifications, public.audit_events to authenticated;
grant update (read_at) on public.notifications to authenticated;
grant usage, select on sequence public.loan_reference_seq, public.booking_reference_seq to authenticated;

create index if not exists loan_requests_borrower_created_idx on public.loan_requests (borrower_id, created_at desc);
create index if not exists loan_requests_status_idx on public.loan_requests (status);
create unique index if not exists one_pending_return_per_loan
    on public.return_requests (loan_id)
    where status = 'Menunggu Cek';
create index if not exists bookings_room_dates_idx on public.bookings (room_name, start_date, end_date);
create index if not exists bookings_borrower_created_idx on public.bookings (borrower_id, created_at desc);
create index if not exists notifications_recipient_created_idx on public.notifications (recipient_id, created_at desc);
create index if not exists fines_borrower_status_idx on public.fines (borrower_id, status);

create trigger profiles_audit
    after insert or update or delete on public.profiles
    for each row execute function public.write_audit_event();
create trigger assets_audit
    after insert or update or delete on public.assets
    for each row execute function public.write_audit_event();
create trigger rooms_audit
    after insert or update or delete on public.rooms
    for each row execute function public.write_audit_event();
create trigger loan_requests_audit
    after insert or update or delete on public.loan_requests
    for each row execute function public.write_audit_event();
create trigger loan_items_audit
    after insert or update or delete on public.loan_items
    for each row execute function public.write_audit_event();
create trigger return_requests_audit
    after insert or update or delete on public.return_requests
    for each row execute function public.write_audit_event();
create trigger return_items_audit
    after insert or update or delete on public.return_items
    for each row execute function public.write_audit_event();
create trigger bookings_audit
    after insert or update or delete on public.bookings
    for each row execute function public.write_audit_event();
create trigger fines_audit
    after insert or update or delete on public.fines
    for each row execute function public.write_audit_event();
create trigger fine_payments_audit
    after insert or update or delete on public.fine_payments
    for each row execute function public.write_audit_event();
