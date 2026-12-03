-- Create the fines table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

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
