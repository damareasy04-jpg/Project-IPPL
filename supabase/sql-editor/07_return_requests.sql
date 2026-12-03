-- Create the return request table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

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
