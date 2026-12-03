-- Extend existing tables for browser workflow data and issue reports.
-- Run after 21_allow_cancelling_ready_loans.sql.

create sequence if not exists public.fine_reference_seq;
create sequence if not exists public.issue_reference_seq;
create sequence if not exists public.procurement_reference_seq;

alter table public.profiles
    add column if not exists suspended_until date,
    add column if not exists details jsonb not null default '{}'::jsonb;

alter table public.loan_requests
    add column if not exists details jsonb not null default '{}'::jsonb;

alter table public.loan_items
    add column if not exists return_history jsonb not null default '[]'::jsonb;

alter table public.bookings
    add column if not exists details jsonb not null default '{}'::jsonb;

alter table public.return_requests
    add column if not exists details jsonb not null default '{}'::jsonb;

alter table public.return_items
    add column if not exists checked_quantity integer not null default 0
        check (checked_quantity >= 0),
    add column if not exists details jsonb not null default '{}'::jsonb;

alter table public.fines
    alter column reference_code set default
        ('DND-' || lpad(nextval('public.fine_reference_seq')::text, 3, '0')),
    add column if not exists details jsonb not null default '{}'::jsonb;

alter table public.fine_payments
    add column if not exists method text not null default '',
    add column if not exists details jsonb not null default '{}'::jsonb;

create table if not exists public.issue_reports (
    id uuid primary key default gen_random_uuid(),
    reference_code text not null unique default
        ('LPR-' || lpad(nextval('public.issue_reference_seq')::text, 3, '0')),
    borrower_id uuid not null references public.profiles(id),
    asset_id text not null references public.assets(id),
    issue_type text not null,
    discovered text not null default '',
    severity text not null,
    incident_date date not null,
    quantity integer not null check (quantity > 0),
    description text not null default '',
    photo_path text,
    status text not null default 'Dilaporkan'
        check (status in ('Dilaporkan', 'Ditinjau Admin', 'Dalam Perbaikan', 'Selesai')),
    applied boolean not null default false,
    resolved_quantity integer not null default 0 check (resolved_quantity >= 0),
    repair_cost numeric(14, 2) not null default 0 check (repair_cost >= 0),
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (resolved_quantity <= quantity)
);

create index if not exists issue_reports_borrower_created_idx
    on public.issue_reports (borrower_id, created_at desc);
create index if not exists issue_reports_status_created_idx
    on public.issue_reports (status, created_at desc);

create table if not exists public.announcements (
    id uuid primary key default gen_random_uuid(),
    title text not null,
    body text not null,
    created_by uuid references public.profiles(id),
    created_at timestamptz not null default now()
);

create table if not exists public.procurement_requests (
    id uuid primary key default gen_random_uuid(),
    reference_code text not null unique default
        ('PRC-' || lpad(nextval('public.procurement_reference_seq')::text, 3, '0')),
    item text not null,
    proposer text not null,
    estimated_amount numeric(14, 2) not null check (estimated_amount > 0),
    realized_amount numeric(14, 2) not null default 0 check (realized_amount >= 0),
    status text not null default 'Diusulkan'
        check (status in ('Diusulkan', 'Disetujui', 'Ditolak', 'Terealisasi')),
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists announcements_created_idx on public.announcements (created_at desc);
create index if not exists procurement_requests_created_idx on public.procurement_requests (created_at desc);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
    ('payment-proofs', 'payment-proofs', false, 5242880, array['image/jpeg', 'image/png', 'image/webp']),
    ('issue-attachments', 'issue-attachments', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "payment_proofs_upload_owner" on storage.objects;
create policy "payment_proofs_upload_owner" on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'payment-proofs'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "payment_proofs_read_owner_or_admin" on storage.objects;
create policy "payment_proofs_read_owner_or_admin" on storage.objects
    for select to authenticated
    using (
        bucket_id = 'payment-proofs'
        and (
            (storage.foldername(name))[1] = (select auth.uid())::text
            or (select public.is_admin())
        )
    );

drop policy if exists "payment_proofs_delete_owner" on storage.objects;
create policy "payment_proofs_delete_owner" on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'payment-proofs'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "issue_attachments_upload_owner" on storage.objects;
create policy "issue_attachments_upload_owner" on storage.objects
    for insert to authenticated
    with check (
        bucket_id = 'issue-attachments'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "issue_attachments_read_owner_or_admin" on storage.objects;
create policy "issue_attachments_read_owner_or_admin" on storage.objects
    for select to authenticated
    using (
        bucket_id = 'issue-attachments'
        and (
            (storage.foldername(name))[1] = (select auth.uid())::text
            or (select public.is_admin())
        )
    );

drop policy if exists "issue_attachments_delete_owner" on storage.objects;
create policy "issue_attachments_delete_owner" on storage.objects
    for delete to authenticated
    using (
        bucket_id = 'issue-attachments'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );


-- Transactional operations for returns, payments, and issue reports.
-- Run after 22_cloud_workflow_tables.sql.

create or replace function public.guard_profile_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if old.id = (select auth.uid()) and not public.is_admin() then
        if (to_jsonb(new) - 'phone' - 'updated_at')
           is distinct from (to_jsonb(old) - 'phone' - 'updated_at') then
            raise exception 'Pengguna hanya dapat mengubah nomor telepon profil sendiri.';
        end if;
    end if;
    return new;
end;
$$;

drop trigger if exists profiles_guard_update on public.profiles;
create trigger profiles_guard_update
    before update on public.profiles
    for each row execute function public.guard_profile_update();

create or replace function public.notify_profile_status_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if old.status is distinct from new.status and new.role = 'Mahasiswa' then
        insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
        values (
            new.id, 'Mahasiswa', 'Status akun diperbarui',
            'Status akun Anda sekarang: ' || new.status || '.',
            'profil', jsonb_build_object('status', new.status)
        );
    end if;
    return new;
end;
$$;

drop trigger if exists profiles_status_notification on public.profiles;
create trigger profiles_status_notification
    after update of status on public.profiles
    for each row execute function public.notify_profile_status_change();

create or replace function public.guard_request_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if old.borrower_id = (select auth.uid()) and not public.is_admin() then
        if tg_table_name = 'bookings' then
            if old.status not in ('Menunggu Persetujuan', 'Disetujui')
               or new.status <> 'Dibatalkan'
               or old.start_date <= (now() at time zone 'Asia/Jakarta')::date
               or (to_jsonb(new) - 'status' - 'updated_at')
                  is distinct from (to_jsonb(old) - 'status' - 'updated_at') then
                raise exception 'Booking hanya dapat dibatalkan sebelum tanggal mulai.';
            end if;
        elsif old.status not in ('Menunggu Persetujuan', 'Siap Diambil')
           or new.status <> 'Dibatalkan'
           or (to_jsonb(new) - 'status' - 'updated_at')
              is distinct from (to_jsonb(old) - 'status' - 'updated_at') then
            raise exception 'User hanya dapat membatalkan permintaan sebelum alat diserahkan.';
        end if;
    end if;
    return new;
end;
$$;

create or replace function public.guard_new_loan_eligibility()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'Menunggu Persetujuan' and exists (
        select 1 from public.profiles
        where id = new.borrower_id and (role <> 'Mahasiswa' or status <> 'Aktif')
    ) then
        raise exception 'Akun ini tidak dapat mengajukan peminjaman.';
    end if;
    if new.status = 'Menunggu Persetujuan' and exists (
        select 1 from public.fines
        where borrower_id = new.borrower_id
          and status in ('Berjalan', 'Belum Dibayar', 'Menunggu Verifikasi')
          and amount > 0
    ) then
        raise exception 'Selesaikan tanggungan denda sebelum mengajukan peminjaman.';
    end if;
    if new.status = 'Menunggu Persetujuan' and exists (
        select 1 from public.issue_reports
        where borrower_id = new.borrower_id
          and issue_type = 'Alat / Komponen Hilang'
          and status <> 'Selesai'
    ) then
        raise exception 'Selesaikan tanggungan kehilangan alat sebelum mengajukan peminjaman.';
    end if;
    return new;
end;
$$;

drop trigger if exists loan_requests_eligibility on public.loan_requests;
create trigger loan_requests_eligibility
    before insert on public.loan_requests
    for each row execute function public.guard_new_loan_eligibility();

create or replace function public.guard_booking_eligibility()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status not in ('Menunggu Persetujuan', 'Disetujui') then return new; end if;
    if not exists (
        select 1 from public.profiles
        where id = new.borrower_id and role = 'Mahasiswa' and status = 'Aktif'
    ) then
        raise exception 'Akun ini tidak dapat melakukan booking.';
    end if;
    if exists (
        select 1 from public.fines
        where borrower_id = new.borrower_id
          and status in ('Berjalan', 'Belum Dibayar', 'Menunggu Verifikasi')
          and amount > 0
    ) or exists (
        select 1 from public.issue_reports
        where borrower_id = new.borrower_id
          and issue_type = 'Alat / Komponen Hilang'
          and status <> 'Selesai'
    ) then
        raise exception 'Selesaikan tanggungan sebelum melakukan booking.';
    end if;
    return new;
end;
$$;

drop trigger if exists bookings_eligibility on public.bookings;
create trigger bookings_eligibility
    before insert or update of status on public.bookings
    for each row execute function public.guard_booking_eligibility();

create or replace function public.notify_announcement()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
    select p.id, 'Mahasiswa', new.title, new.body, 'dashboard',
           jsonb_build_object('announcement_id', new.id)
    from public.profiles p
    where p.role = 'Mahasiswa' and p.status <> 'Nonaktif';
    return new;
end;
$$;

drop trigger if exists announcements_notify on public.announcements;
create trigger announcements_notify
    after insert on public.announcements
    for each row execute function public.notify_announcement();

create or replace function public.create_return_request(
    p_loan_id uuid,
    p_items jsonb,
    p_note text default ''
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    loan_row public.loan_requests%rowtype;
    request_id uuid;
    requested_count integer;
    distinct_count integer;
begin
    if actor_id is null then raise exception 'Silakan masuk terlebih dahulu.'; end if;
    if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
        raise exception 'Pilih setidaknya satu alat untuk dikembalikan.';
    end if;

    select * into loan_row
    from public.loan_requests
    where id = p_loan_id and borrower_id = actor_id
    for update;
    if not found or loan_row.status not in ('Dipinjam', 'Terlambat') then
        raise exception 'Peminjaman ini tidak dapat diajukan untuk pengembalian.';
    end if;
    if exists (
        select 1 from public.return_requests
        where loan_id = p_loan_id and status = 'Menunggu Cek'
    ) then
        raise exception 'Pengajuan pengembalian sebelumnya masih menunggu pemeriksaan.';
    end if;
    if exists (
        select 1 from public.profiles
        where id = actor_id and status <> 'Aktif'
    ) then
        raise exception 'Akun tidak aktif.';
    end if;
    if exists (
        select 1
        from jsonb_array_elements(p_items) requested(value)
        where coalesce(value ->> 'quantity', '') !~ '^[1-9][0-9]*$'
           or nullif(value ->> 'loan_item_id', '') is null
    ) then
        raise exception 'Jumlah atau rincian alat tidak valid.';
    end if;

    select count(*)::integer, count(distinct value ->> 'loan_item_id')::integer
    into requested_count, distinct_count
    from jsonb_array_elements(p_items) requested(value);
    if requested_count <> distinct_count then raise exception 'Alat yang sama tidak boleh didaftarkan dua kali.'; end if;

    if exists (
        select 1
        from jsonb_to_recordset(p_items) as requested(loan_item_id uuid, quantity integer)
        left join public.loan_items li on li.id = requested.loan_item_id and li.loan_id = p_loan_id
        where li.id is null
           or requested.quantity > li.quantity - li.returned_quantity
    ) then
        raise exception 'Jumlah pengembalian melebihi sisa alat yang dipinjam.';
    end if;

    insert into public.return_requests (loan_id, borrower_id, note)
    values (p_loan_id, actor_id, coalesce(p_note, ''))
    returning id into request_id;

    insert into public.return_items (return_request_id, loan_item_id, quantity)
    select request_id, requested.loan_item_id, requested.quantity
    from jsonb_to_recordset(p_items) as requested(loan_item_id uuid, quantity integer);

    return request_id;
end;
$$;

revoke all on function public.create_return_request(uuid, jsonb, text) from public, anon;
grant execute on function public.create_return_request(uuid, jsonb, text) to authenticated;

create or replace function public.review_return_request(
    p_return_request_id uuid,
    p_decisions jsonb,
    p_note text default ''
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    return_row public.return_requests%rowtype;
    loan_row public.loan_requests%rowtype;
    decision record;
    item_row public.return_items%rowtype;
    loan_item_row public.loan_items%rowtype;
    asset_row public.assets%rowtype;
    policy_config jsonb;
    local_today date := (now() at time zone 'Asia/Jakarta')::date;
    late_days integer;
    returned_total integer := 0;
    remaining_total integer;
    frozen_amount numeric(14, 2);
    fine_amount numeric(14, 2);
    fine_row public.fines%rowtype;
    recent_fine_count integer;
    freeze_days integer;
    freeze_threshold integer;
    freeze_repeat_count integer;
    issue_kind text;
    report_details jsonb;
begin
    if not public.is_admin() then raise exception 'Hanya Admin yang dapat memeriksa pengembalian.'; end if;
    if p_decisions is null or jsonb_typeof(p_decisions) <> 'array' then raise exception 'Rincian pemeriksaan tidak valid.'; end if;

    select * into return_row
    from public.return_requests
    where id = p_return_request_id
    for update;
    if not found or return_row.status <> 'Menunggu Cek' then
        raise exception 'Pengajuan pengembalian tidak lagi menunggu pemeriksaan.';
    end if;
    select * into loan_row from public.loan_requests where id = return_row.loan_id for update;
    select config into policy_config from public.app_policies where id = 1;
    late_days := case when local_today > loan_row.due_date
        then public.business_days_inclusive(loan_row.due_date + 1, local_today) else 0 end;

    if exists (
        select 1
        from jsonb_to_recordset(p_decisions) as submitted(return_item_id uuid, quantity integer, condition text)
        left join public.return_items ri
            on ri.id = submitted.return_item_id and ri.return_request_id = p_return_request_id
        where ri.id is null
           or submitted.quantity is null
           or submitted.quantity < 0
           or submitted.quantity > ri.quantity
           or submitted.condition is null
           or submitted.condition not in ('Baik', 'Rusak', 'Hilang')
    ) then
        raise exception 'Jumlah atau kondisi pengembalian tidak valid.';
    end if;
    if (select count(*) from jsonb_array_elements(p_decisions)) <>
       (select count(distinct decision.value ->> 'return_item_id')
        from jsonb_array_elements(p_decisions) as decision(value)) then
        raise exception 'Setiap alat hanya boleh diperiksa satu kali.';
    end if;
    if (select count(*) from jsonb_array_elements(p_decisions)) <>
       (select count(*) from public.return_items where return_request_id = p_return_request_id) then
        raise exception 'Semua alat pada permintaan harus diperiksa.';
    end if;

    for decision in
        select submitted.return_item_id, submitted.quantity, submitted.condition,
               coalesce(submitted.note, '') as note
        from jsonb_to_recordset(p_decisions)
            as submitted(return_item_id uuid, quantity integer, condition text, note text)
    loop
        select * into item_row
        from public.return_items
        where id = decision.return_item_id and return_request_id = p_return_request_id
        for update;
        select * into loan_item_row from public.loan_items where id = item_row.loan_item_id for update;
        if decision.quantity > loan_item_row.quantity - loan_item_row.returned_quantity then
            raise exception 'Jumlah yang diterima melebihi sisa alat pinjaman.';
        end if;

        update public.return_items
        set checked_quantity = decision.quantity,
            condition = decision.condition,
            note = decision.note
        where id = item_row.id;

        if decision.quantity > 0 then
            update public.loan_items
            set returned_quantity = returned_quantity + decision.quantity,
                return_history = return_history || jsonb_build_array(jsonb_build_object(
                    'qty', decision.quantity,
                    'condition', decision.condition,
                    'date', local_today,
                    'note', coalesce(p_note, '')
                ))
            where id = loan_item_row.id;
            returned_total := returned_total + decision.quantity;

            if decision.condition in ('Rusak', 'Hilang') then
                select * into asset_row from public.assets where id = loan_item_row.asset_id for update;
                if decision.condition = 'Hilang' then
                    update public.assets set lost = least(total - damaged, lost + decision.quantity)
                    where id = asset_row.id;
                    issue_kind := 'Alat / Komponen Hilang';
                else
                    update public.assets set damaged = least(total - lost, damaged + decision.quantity)
                    where id = asset_row.id;
                    issue_kind := 'Rusak Fisik';
                end if;
                report_details := jsonb_build_object(
                    'nama', (select name from public.profiles where id = return_row.borrower_id),
                    'applied', true,
                    'history', jsonb_build_array(jsonb_build_object(
                        'tahap', 'Dilaporkan', 't', now(), 'oleh', (select name from public.profiles where id = return_row.borrower_id),
                        'catatan', coalesce(p_note, '')
                    )),
                    'return_request_id', p_return_request_id
                );
                insert into public.issue_reports (
                    borrower_id, asset_id, issue_type, discovered, severity, incident_date,
                    quantity, description, status, applied, details
                ) values (
                    return_row.borrower_id, loan_item_row.asset_id, issue_kind, 'Saat pengembalian',
                    'Berat', local_today, decision.quantity,
                    'Ditemukan saat pengembalian ' || loan_row.reference_code || '. ' || coalesce(p_note, ''),
                    'Dilaporkan', true, report_details
                );
            end if;
        end if;
    end loop;

    select coalesce(sum(quantity - returned_quantity), 0)::integer
    into remaining_total
    from public.loan_items
    where loan_id = loan_row.id;

    select * into fine_row
    from public.fines
    where loan_id = loan_row.id and status = 'Berjalan'
    for update;

    if fine_row.id is not null then
        frozen_amount := coalesce((fine_row.details ->> 'frozenNominal')::numeric, 0)
            + least(coalesce((policy_config ->> 'dendaMaks')::numeric, 100000),
                    late_days * returned_total * coalesce((policy_config ->> 'dendaHari')::numeric, 5000));
        fine_amount := least(coalesce((policy_config ->> 'dendaMaks')::numeric, 100000),
            frozen_amount + least(coalesce((policy_config ->> 'dendaMaks')::numeric, 100000),
                late_days * remaining_total * coalesce((policy_config ->> 'dendaHari')::numeric, 5000)));
        update public.fines
        set amount = fine_amount,
            status = case when remaining_total = 0 then 'Belum Dibayar' else 'Berjalan' end,
            details = details || jsonb_build_object(
                'frozenNominal', frozen_amount,
                'qtyAktif', remaining_total,
                'hari', late_days,
                'dikembalikan', case when remaining_total = 0 then local_today::text else null end
            )
        where id = fine_row.id;
    elsif late_days > 0 then
        fine_amount := least(coalesce((policy_config ->> 'dendaMaks')::numeric, 100000),
            late_days * (remaining_total + returned_total) * coalesce((policy_config ->> 'dendaHari')::numeric, 5000));
        insert into public.fines (reference_code, loan_id, borrower_id, amount, reason, due_date, status, details)
        values (
            'DND-' || lpad(nextval('public.fine_reference_seq')::text, 3, '0'),
            loan_row.id, loan_row.borrower_id, fine_amount, 'Denda keterlambatan', loan_row.due_date,
            case when remaining_total = 0 then 'Belum Dibayar' else 'Berjalan' end,
            jsonb_build_object('hari', late_days, 'qtyAktif', remaining_total, 'frozenNominal', least(
                coalesce((policy_config ->> 'dendaMaks')::numeric, 100000),
                late_days * returned_total * coalesce((policy_config ->> 'dendaHari')::numeric, 5000)
            ))
        );
    end if;

    update public.loan_requests
    set status = case when remaining_total = 0 then 'Selesai'
                      when late_days > 0 then 'Terlambat' else 'Dipinjam' end,
        details = details || jsonb_build_object('dikembalikan', case when remaining_total = 0 then local_today::text else null end)
    where id = loan_row.id;
    update public.return_requests
    set status = 'Selesai',
        reviewed_by = actor_id,
        reviewed_at = now(),
        note = coalesce(p_note, '')
    where id = return_row.id;

    if remaining_total = 0 then
        select
            coalesce((policy_config ->> 'batasBeku')::integer, 7),
            coalesce((policy_config ->> 'lamaBeku')::integer, 14),
            coalesce((policy_config ->> 'kaliTerlambat')::integer, 3)
        into freeze_threshold, freeze_days, freeze_repeat_count;
        select count(*)::integer into recent_fine_count
        from public.fines
        where borrower_id = return_row.borrower_id
          and created_at >= now() - interval '182 days';
        if (late_days > freeze_threshold or recent_fine_count >= freeze_repeat_count)
           and exists (
               select 1 from public.profiles
               where id = return_row.borrower_id and status = 'Aktif'
           ) then
            update public.profiles
            set status = 'Dibekukan', suspended_until = local_today + freeze_days
            where id = return_row.borrower_id;
            insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
            values (
                return_row.borrower_id, 'Mahasiswa', 'Akses pinjam dibekukan',
                'Akses pinjam dibekukan sampai ' || (local_today + freeze_days)::text || ' akibat keterlambatan.',
                'sanksi', jsonb_build_object('loan_id', loan_row.id)
            );
        end if;
    end if;

    insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
    values (
        return_row.borrower_id, 'Mahasiswa',
        case when remaining_total = 0 then 'Pengembalian selesai' else 'Pengembalian sebagian selesai' end,
        loan_row.reference_code || ': ' || case when remaining_total = 0 then 'semua alat telah dikembalikan.' else 'pengembalian sebagian telah dicatat.' end,
        'pengembalian', jsonb_build_object('loan_id', loan_row.id)
    );
end;
$$;

revoke all on function public.review_return_request(uuid, jsonb, text) from public, anon;
grant execute on function public.review_return_request(uuid, jsonb, text) to authenticated;

create or replace function public.submit_fine_payment(
    p_fine_id uuid,
    p_method text,
    p_proof_path text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    fine_row public.fines%rowtype;
    payment_id uuid;
begin
    select * into fine_row from public.fines
    where id = p_fine_id and borrower_id = actor_id
    for update;
    if not found or fine_row.status <> 'Belum Dibayar' then
        raise exception 'Denda tidak tersedia untuk pembayaran.';
    end if;
    if p_method not in ('QRIS', 'Transfer Bank', 'Tunai') then raise exception 'Metode pembayaran tidak valid.'; end if;
    if p_method = 'Tunai' and nullif(p_proof_path, '') is not null then raise exception 'Pembayaran tunai tidak memerlukan bukti unggahan.'; end if;
    if p_method <> 'Tunai' and nullif(p_proof_path, '') is null then raise exception 'Bukti pembayaran wajib diunggah.'; end if;
    if p_proof_path is not null and split_part(p_proof_path, '/', 1) <> actor_id::text then
        raise exception 'Bukti pembayaran tidak valid.';
    end if;

    insert into public.fine_payments (fine_id, borrower_id, amount, proof_path, method, details)
    values (fine_row.id, actor_id, fine_row.amount, p_proof_path, p_method, jsonb_build_object('submitted_at', now()))
    returning id into payment_id;
    update public.fines
    set status = 'Menunggu Verifikasi',
        details = details || jsonb_build_object('metode', p_method, 'dibayarAt', now())
    where id = fine_row.id;
    insert into public.notifications (recipient_role, title, description, view_key, data)
    values ('Admin', 'Pembayaran denda perlu verifikasi',
            fine_row.reference_code || ' menunggu verifikasi pembayaran.',
            'fines', jsonb_build_object('fine_id', fine_row.id, 'payment_id', payment_id));
    return payment_id;
end;
$$;

revoke all on function public.submit_fine_payment(uuid, text, text) from public, anon;
grant execute on function public.submit_fine_payment(uuid, text, text) to authenticated;

create or replace function public.review_fine_payment(
    p_payment_id uuid,
    p_decision text,
    p_reason text default ''
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    payment_row public.fine_payments%rowtype;
begin
    if not public.is_admin() then raise exception 'Hanya Admin yang dapat memverifikasi pembayaran.'; end if;
    if p_decision not in ('Disetujui', 'Ditolak') then raise exception 'Keputusan pembayaran tidak valid.'; end if;
    if p_decision = 'Ditolak' and nullif(trim(p_reason), '') is null then raise exception 'Alasan penolakan wajib diisi.'; end if;
    select * into payment_row from public.fine_payments where id = p_payment_id for update;
    if not found or payment_row.status <> 'Menunggu Verifikasi' then
        raise exception 'Pembayaran tidak lagi menunggu verifikasi.';
    end if;
    update public.fine_payments
    set status = p_decision, rejection_reason = case when p_decision = 'Ditolak' then trim(p_reason) else null end,
        reviewed_by = actor_id, reviewed_at = now(),
        details = details || jsonb_build_object('review_reason', nullif(trim(p_reason), ''))
    where id = payment_row.id;
    update public.fines
    set status = case when p_decision = 'Disetujui' then 'Lunas' else 'Belum Dibayar' end,
        details = details || jsonb_build_object(
            'metode', payment_row.method,
            'bukti', payment_row.proof_path,
            'catatan', case when p_decision = 'Ditolak' then trim(p_reason) else null end,
            'dikonfirmasiAt', case when p_decision = 'Disetujui' then now()::text else null end
        )
    where id = payment_row.fine_id;
    insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
    values (
        payment_row.borrower_id, 'Mahasiswa',
        case when p_decision = 'Disetujui' then 'Pembayaran denda diverifikasi' else 'Bukti pembayaran ditolak' end,
        case when p_decision = 'Disetujui' then 'Pembayaran denda Anda telah disetujui.'
             else 'Bukti pembayaran ditolak: ' || trim(p_reason) end,
        'sanksi', jsonb_build_object('fine_id', payment_row.fine_id)
    );
end;
$$;

revoke all on function public.review_fine_payment(uuid, text, text) from public, anon;
grant execute on function public.review_fine_payment(uuid, text, text) to authenticated;

create or replace function public.settle_fine_cash(p_fine_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    fine_row public.fines%rowtype;
begin
    if not public.is_admin() then raise exception 'Hanya Admin yang dapat mengonfirmasi pembayaran tunai.'; end if;
    select * into fine_row from public.fines where id = p_fine_id for update;
    if not found or fine_row.status <> 'Belum Dibayar' then
        raise exception 'Denda tidak tersedia untuk pembayaran tunai.';
    end if;
    update public.fines
    set status = 'Lunas',
        details = details || jsonb_build_object('metode', 'Tunai di lab', 'dikonfirmasiAt', now())
    where id = fine_row.id;
    insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
    values (fine_row.borrower_id, 'Mahasiswa', 'Pembayaran denda diverifikasi',
            fine_row.reference_code || ' telah dinyatakan lunas.', 'sanksi',
            jsonb_build_object('fine_id', fine_row.id));
end;
$$;

revoke all on function public.settle_fine_cash(uuid) from public, anon;
grant execute on function public.settle_fine_cash(uuid) to authenticated;

create or replace function public.refresh_overdue_loans()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    loan_row record;
    policy_config jsonb;
    local_today date := (now() at time zone 'Asia/Jakarta')::date;
    late_days integer;
    remaining_quantity integer;
    total_quantity integer;
    fine_row public.fines%rowtype;
    frozen_amount numeric(14, 2);
    fine_amount numeric(14, 2);
    daily_rate numeric(14, 2);
    max_fine numeric(14, 2);
begin
    if not public.is_admin() then raise exception 'Hanya Admin yang dapat memperbarui denda berjalan.'; end if;
    update public.profiles
    set status = 'Aktif', suspended_until = null
    where status = 'Dibekukan' and suspended_until < local_today;
    select config into policy_config from public.app_policies where id = 1;
    daily_rate := coalesce((policy_config ->> 'dendaHari')::numeric, 5000);
    max_fine := coalesce((policy_config ->> 'dendaMaks')::numeric, 100000);

    for loan_row in
        select l.id, l.borrower_id, l.reference_code, l.due_date
        from public.loan_requests l
        where l.status in ('Dipinjam', 'Terlambat') and l.due_date < local_today
        for update of l
    loop
        late_days := public.business_days_inclusive(loan_row.due_date + 1, local_today);
        select coalesce(sum(quantity - returned_quantity), 0)::integer, coalesce(sum(quantity), 0)::integer
        into remaining_quantity, total_quantity
        from public.loan_items
        where loan_id = loan_row.id;
        if remaining_quantity <= 0 or late_days <= 0 then continue; end if;
        update public.loan_requests set status = 'Terlambat' where id = loan_row.id and status <> 'Terlambat';

        select * into fine_row from public.fines
        where loan_id = loan_row.id
        order by created_at desc
        limit 1
        for update;
        if not found then
            fine_amount := least(max_fine, late_days * remaining_quantity * daily_rate);
            insert into public.fines (loan_id, borrower_id, amount, reason, due_date, status, details)
            values (
                loan_row.id, loan_row.borrower_id, fine_amount, 'Denda keterlambatan', loan_row.due_date,
                'Berjalan', jsonb_build_object(
                    'hari', late_days, 'qty', total_quantity, 'qtyAktif', remaining_quantity,
                    'frozenNominal', 0, 'jatuhTempo', loan_row.due_date
                )
            );
            insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
            values (loan_row.borrower_id, 'Mahasiswa', 'Peminjaman terlambat',
                    loan_row.reference_code || ' melewati batas pengembalian. Denda berjalan telah dibuat.',
                    'sanksi', jsonb_build_object('loan_id', loan_row.id));
            insert into public.notifications (recipient_role, title, description, view_key, data)
            values ('Admin', 'Peminjaman terlambat', loan_row.reference_code || ' melewati batas pengembalian.',
                    'loans', jsonb_build_object('loan_id', loan_row.id));
        elsif fine_row.status = 'Berjalan' then
            frozen_amount := coalesce((fine_row.details ->> 'frozenNominal')::numeric, 0);
            fine_amount := least(max_fine, frozen_amount + least(max_fine, late_days * remaining_quantity * daily_rate));
            update public.fines
            set amount = fine_amount,
                details = details || jsonb_build_object(
                    'hari', late_days, 'qtyAktif', remaining_quantity
                )
            where id = fine_row.id;
        end if;
    end loop;
end;
$$;

revoke all on function public.refresh_overdue_loans() from public, anon;
grant execute on function public.refresh_overdue_loans() to authenticated;

create or replace function public.create_issue_report(
    p_asset_id text,
    p_issue_type text,
    p_discovered text,
    p_severity text,
    p_incident_date date,
    p_quantity integer,
    p_description text,
    p_photo_path text default null
)
returns table (report_id uuid, reference_code text)
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    profile_row public.profiles%rowtype;
    asset_row public.assets%rowtype;
    report_row public.issue_reports%rowtype;
    borrowed_quantity integer;
    max_quantity integer;
begin
    select * into profile_row from public.profiles where id = actor_id;
    if not found or profile_row.role <> 'Mahasiswa' or profile_row.status <> 'Aktif' then
        raise exception 'Akun ini tidak dapat membuat laporan.';
    end if;
    if p_issue_type not in ('Rusak Fisik', 'Tidak Menyala / Error', 'Performa Tidak Normal',
        'Komponen Kurang / Tidak Lengkap', 'Alat / Komponen Hilang', 'Lainnya')
        or p_severity not in ('Ringan', 'Sedang', 'Berat')
        or p_incident_date > (now() at time zone 'Asia/Jakarta')::date
        or p_quantity < 1 then
        raise exception 'Rincian laporan tidak valid.';
    end if;
    select * into asset_row from public.assets where id = p_asset_id and not is_deleted for update;
    if not found then raise exception 'Aset tidak ditemukan atau tidak aktif.'; end if;
    select coalesce(sum(li.quantity - li.returned_quantity), 0)::integer
    into borrowed_quantity
    from public.loan_requests l
    join public.loan_items li on li.loan_id = l.id
    where l.borrower_id = actor_id and li.asset_id = p_asset_id
      and l.status in ('Dipinjam', 'Terlambat');
    max_quantity := case when borrowed_quantity > 0 then borrowed_quantity else asset_row.total end;
    if p_quantity > max_quantity then raise exception 'Jumlah unit terdampak melebihi batas yang dapat dilaporkan.'; end if;
    if p_issue_type <> 'Alat / Komponen Hilang' and nullif(p_photo_path, '') is null then
        raise exception 'Foto bukti wajib diunggah untuk jenis laporan ini.';
    end if;
    if p_photo_path is not null and split_part(p_photo_path, '/', 1) <> actor_id::text then
        raise exception 'Foto laporan tidak valid.';
    end if;
    insert into public.issue_reports (
        borrower_id, asset_id, issue_type, discovered, severity, incident_date, quantity,
        description, photo_path, details
    ) values (
        actor_id, p_asset_id, p_issue_type, coalesce(p_discovered, ''), p_severity, p_incident_date,
        p_quantity, coalesce(p_description, ''), p_photo_path,
        jsonb_build_object('nama', profile_row.name, 'history', jsonb_build_array(jsonb_build_object(
            'tahap', 'Dilaporkan', 't', now(), 'oleh', profile_row.name, 'catatan', ''
        )))
    ) returning * into report_row;
    insert into public.notifications (recipient_role, title, description, view_key, data)
    values ('Admin', 'Laporan kendala baru', profile_row.name || ' melaporkan ' || asset_row.name || ' (' || p_issue_type || ').',
            'issues', jsonb_build_object('report_id', report_row.id));
    return query select report_row.id, report_row.reference_code;
end;
$$;

revoke all on function public.create_issue_report(text, text, text, text, date, integer, text, text) from public, anon;
grant execute on function public.create_issue_report(text, text, text, text, date, integer, text, text) to authenticated;

create or replace function public.advance_issue_report(
    p_report_id uuid,
    p_next_stage integer,
    p_payload jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor_id uuid := (select auth.uid());
    report_row public.issue_reports%rowtype;
    asset_row public.assets%rowtype;
    next_status text;
    note text := trim(coalesce(p_payload ->> 'catatan', ''));
    amount integer;
    repair_cost_value numeric(14, 2);
    is_lost boolean;
    history jsonb;
begin
    if not public.is_admin() then raise exception 'Hanya Admin yang dapat memperbarui laporan.'; end if;
    select * into report_row from public.issue_reports where id = p_report_id for update;
    if not found then raise exception 'Laporan tidak ditemukan.'; end if;
    if p_next_stage is distinct from (
        case report_row.status
            when 'Dilaporkan' then 1
            when 'Ditinjau Admin' then 2
            when 'Dalam Perbaikan' then 3
            else 0
        end
    ) then
        raise exception 'Tahap laporan sudah berubah atau tindakan tidak sesuai alur.';
    end if;
    select * into asset_row from public.assets where id = report_row.asset_id for update;
    is_lost := report_row.issue_type = 'Alat / Komponen Hilang';
    history := coalesce(report_row.details -> 'history', '[]'::jsonb);

    if p_next_stage = 1 then
        next_status := 'Ditinjau Admin';
    elsif p_next_stage = 2 then
        if not report_row.applied then
            if is_lost then
                if report_row.quantity > asset_row.total - asset_row.damaged - asset_row.lost then raise exception 'Stok alat hilang tidak valid.'; end if;
                update public.assets set lost = lost + report_row.quantity where id = asset_row.id;
            else
                if report_row.quantity > asset_row.total - asset_row.damaged - asset_row.lost then raise exception 'Stok alat rusak tidak valid.'; end if;
                update public.assets set damaged = damaged + report_row.quantity where id = asset_row.id;
            end if;
        end if;
        next_status := 'Dalam Perbaikan';
    else
        if is_lost then
            if note = '' then raise exception 'Catatan penyelesaian wajib diisi.'; end if;
            amount := case when coalesce(p_payload ->> 'jumlahPenyelesaian', '') ~ '^[1-9][0-9]*$'
                then (p_payload ->> 'jumlahPenyelesaian')::integer else null end;
            if amount is distinct from report_row.quantity then raise exception 'Jumlah penyelesaian harus sesuai laporan.'; end if;
            if p_payload ->> 'metodePenyelesaian' = 'Penggantian unit setara' then
                update public.assets set total = total + amount where id = asset_row.id;
            elsif p_payload ->> 'metodePenyelesaian' = 'Kompensasi / penyelesaian administratif' then
                null;
            else
                raise exception 'Metode penyelesaian tidak valid.';
            end if;
            next_status := 'Selesai';
        else
            amount := case when coalesce(p_payload ->> 'jumlahPulih', '') ~ '^[1-9][0-9]*$'
                then (p_payload ->> 'jumlahPulih')::integer else null end;
            repair_cost_value := case when coalesce(p_payload ->> 'biaya', '') ~ '^[0-9]+([.][0-9]+)?$'
                then (p_payload ->> 'biaya')::numeric else null end;
            if amount is null or repair_cost_value is null
                or amount > report_row.quantity - report_row.resolved_quantity
                or amount > asset_row.damaged then raise exception 'Jumlah unit pulih atau biaya perbaikan tidak valid.'; end if;
            update public.assets
            set damaged = damaged - amount,
                details = details || jsonb_build_object('servis',
                    coalesce((details ->> 'servis')::numeric, 0) + repair_cost_value)
            where id = asset_row.id;
            next_status := case when report_row.resolved_quantity + amount = report_row.quantity
                then 'Selesai' else 'Dalam Perbaikan' end;
        end if;
    end if;

    history := history || jsonb_build_array(jsonb_build_object(
        'tahap', next_status, 't', now(),
        'oleh', (select name from public.profiles where id = actor_id),
        'catatan', note
    ));
    update public.issue_reports
    set status = next_status,
        applied = case when p_next_stage >= 2 then true else applied end,
        resolved_quantity = case when p_next_stage = 3 and not is_lost then resolved_quantity + amount else resolved_quantity end,
        repair_cost = case when p_next_stage = 3 and not is_lost then issue_reports.repair_cost + repair_cost_value else issue_reports.repair_cost end,
        details = details || jsonb_build_object(
            'history', history,
            'penyelesaian', case when p_next_stage = 3 and is_lost then jsonb_build_object(
                'metode', p_payload ->> 'metodePenyelesaian', 'jumlah', amount, 'catatan', note, 't', now(),
                'oleh', (select name from public.profiles where id = actor_id)
            ) else details -> 'penyelesaian' end,
            'jumlahDipulihkan', case when p_next_stage = 3 and not is_lost then to_jsonb(resolved_quantity + amount)
                else details -> 'jumlahDipulihkan' end
        )
    where id = report_row.id;
    insert into public.notifications (recipient_id, recipient_role, title, description, view_key, data)
    values (report_row.borrower_id, 'Mahasiswa', 'Laporan ' || report_row.reference_code || ': ' || next_status,
            coalesce(asset_row.name, report_row.asset_id) || ' - ' || coalesce(note, 'Status laporan diperbarui Admin.'),
            'pelaporan', jsonb_build_object('report_id', report_row.id));
end;
$$;

revoke all on function public.advance_issue_report(uuid, integer, jsonb) from public, anon;
grant execute on function public.advance_issue_report(uuid, integer, jsonb) to authenticated;


-- Enable RLS and permissions for the cloud workflow additions.
-- Run after 23_cloud_workflow_functions.sql.

alter table public.issue_reports enable row level security;
alter table public.announcements enable row level security;
alter table public.procurement_requests enable row level security;

drop policy if exists "issue_reports_read_owner_or_admin" on public.issue_reports;
create policy "issue_reports_read_owner_or_admin" on public.issue_reports
    for select to authenticated
    using (borrower_id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "issue_reports_admin_manage" on public.issue_reports;
create policy "issue_reports_admin_manage" on public.issue_reports
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "announcements_read_authenticated" on public.announcements;
create policy "announcements_read_authenticated" on public.announcements
    for select to authenticated using (true);

drop policy if exists "announcements_admin_manage" on public.announcements;
create policy "announcements_admin_manage" on public.announcements
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "procurement_admin_manage" on public.procurement_requests;
create policy "procurement_admin_manage" on public.procurement_requests
    for all to authenticated
    using ((select public.is_admin()))
    with check ((select public.is_admin()));

drop policy if exists "bookings_cancel_own_pending" on public.bookings;
create policy "bookings_cancel_own_pending" on public.bookings
    for update to authenticated
    using (
        borrower_id = (select auth.uid())
        and status in ('Menunggu Persetujuan', 'Disetujui')
        and start_date > (now() at time zone 'Asia/Jakarta')::date
    )
    with check (borrower_id = (select auth.uid()) and status = 'Dibatalkan');

revoke update on public.profiles from authenticated;
grant update (phone, nim, name, email, role, status, program_study, suspended_until, details, updated_at)
    on public.profiles to authenticated;
grant select, update on public.profiles to service_role;

grant select, update on public.loan_items to authenticated;
grant select, insert, update on public.issue_reports to authenticated;
grant select, insert, update on public.fine_payments to authenticated;
grant select, insert, update, delete on public.announcements, public.procurement_requests to authenticated;
grant usage, select on sequence public.fine_reference_seq, public.issue_reference_seq, public.procurement_reference_seq to authenticated;
grant execute on function public.settle_fine_cash(uuid) to authenticated;
grant execute on function public.refresh_overdue_loans() to authenticated;
grant execute on function public.create_return_request(uuid, jsonb, text) to authenticated;
grant execute on function public.review_return_request(uuid, jsonb, text) to authenticated;
grant execute on function public.submit_fine_payment(uuid, text, text) to authenticated;
grant execute on function public.review_fine_payment(uuid, text, text) to authenticated;
grant execute on function public.create_issue_report(text, text, text, text, date, integer, text, text) to authenticated;
grant execute on function public.advance_issue_report(uuid, integer, jsonb) to authenticated;

drop trigger if exists issue_reports_audit on public.issue_reports;
create trigger issue_reports_audit
    after insert or update or delete on public.issue_reports
    for each row execute function public.write_audit_event();

drop trigger if exists announcements_audit on public.announcements;
create trigger announcements_audit
    after insert or update or delete on public.announcements
    for each row execute function public.write_audit_event();

drop trigger if exists procurement_requests_audit on public.procurement_requests;
create trigger procurement_requests_audit
    after insert or update or delete on public.procurement_requests
    for each row execute function public.write_audit_event();
