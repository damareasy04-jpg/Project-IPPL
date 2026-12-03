-- Create the fine payment table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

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
