-- Create the loan item table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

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
