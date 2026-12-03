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
