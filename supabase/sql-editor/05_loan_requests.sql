-- Create the loan request table and its reference sequence.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create sequence if not exists public.loan_reference_seq;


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
